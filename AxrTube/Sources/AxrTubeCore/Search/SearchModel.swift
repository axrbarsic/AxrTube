import Foundation
import Observation

/// Поиск: подсказки, прошлые запросы и выдача в том порядке, в каком её прислал YouTube.
@MainActor @Observable
public final class SearchModel {
    /// То, что сейчас набрано в строке.
    public var query = ""
    public private(set) var filter = SearchFilter.default
    /// Запрос, по которому показана выдача; `nil`, пока ничего не искали.
    public private(set) var activeQuery: String?
    public private(set) var results: [Video] = []
    public private(set) var suggestions: [String] = []
    private var history: [SearchHistoryEntry] = []

    private var cursor = PageCursor()
    private let loader = ListLoader()
    private let dates = DateLookup()
    private let catalog: any YouTubeCatalog
    private let store: SearchHistoryStore
    @ObservationIgnored private var hidden: HiddenVideoWatch?

    public init(catalog: any YouTubeCatalog, history store: SearchHistoryStore = .shared) {
        (self.catalog, self.store) = (catalog, store)
        hidden = HiddenVideoWatch { [weak self] id in self?.results.removeAll { $0.id == id } }
        Task { [weak self] in
            let saved = await store.all
            self?.history = saved
        }
    }

    public var isLoading: Bool { loader.stage != nil }
    public var error: (any Error)? { loader.failure }
    public var canLoadMore: Bool { cursor.next != nil }

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Подсказки

    /// Вызывается при каждой правке строки; следующая правка отменяет этот вызов.
    public func suggest() async {
        let text = query
        guard !typed.isEmpty else { return suggestions = [] }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await catalog.suggestions(for: text)) ?? []
        if !Task.isCancelled, query == text { suggestions = found }
    }

    /// Прошлые запросы, похожие на набранное.
    public var recent: [SearchHistoryEntry] {
        typed.isEmpty ? history : history.filter { $0.query.localizedCaseInsensitiveContains(typed) }
    }

    public func forget(_ entry: SearchHistoryEntry) { editHistory { await $0.remove(entry.query) } }
    public func forgetAll() { editHistory { await $0.clear() } }

    private func editHistory(_ change: @escaping @Sendable (SearchHistoryStore) async -> Void) {
        Task {
            await change(store)
            history = await store.all
        }
    }

    // MARK: Выдача

    public func search() { search(for: typed) }

    public func search(for text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return leave() }
        query = text
        editHistory { await $0.add(text) }
        start(text)
    }

    public func apply(_ filter: SearchFilter) {
        self.filter = filter
        if let activeQuery { start(activeQuery) }
    }

    /// Прежняя выдача остаётся на экране, пока не придёт новая.
    public func refresh() async {
        guard let activeQuery else { return }
        await load(activeQuery).value
    }

    /// Возврат к прошлым запросам: от выдачи не остаётся ничего, даже фильтра.
    public func leave() {
        loader.stop()
        dates.stop()
        (query, activeQuery, filter) = ("", nil, .default)
        (results, suggestions, cursor) = ([], [], PageCursor())
    }

    private func start(_ text: String) {
        (activeQuery, results, cursor) = (text, [], PageCursor())
        load(text)
    }

    @discardableResult
    private func load(_ text: String) -> Task<Void, Never> {
        dates.stop()
        return loader.start(.first) { [self] in
            let page = try await retrying("поиск") { try await catalog.search(text, after: nil, filter: filter) }
            try Task.checkCancellation()
            (results, cursor) = (page.videos.new(), PageCursor(startingAt: page.nextPageToken))
            findDates()
        }
    }

    public func loadMore() {
        guard let activeQuery, let next = cursor.next, !isLoading else { return }
        loader.start(.more) { [self] in
            let page = try await retrying("поиск") { try await catalog.search(activeQuery, after: next, filter: filter) }
            try Task.checkCancellation()
            results += page.videos.new(comparedTo: results)
            cursor.move(to: page.nextPageToken)
            findDates()
        }
    }

    private func findDates() {
        dates.start(for: results, in: catalog) { [weak self] dated in
            guard let self else { return }
            results = results.takingDates(from: dated)
        }
    }
}
