import Foundation

/// Последние поисковые запросы, новые сверху.
public actor SearchHistoryStore {
    public static let shared = SearchHistoryStore(defaults: .standard)
    private static let capacity = 50

    public private(set) var all: [SearchHistoryEntry] { didSet { saved.save(all) } }
    private let saved: SavedValue<[SearchHistoryEntry]>

    private init(defaults: UserDefaults) {
        saved = SavedValue("axr_search_history", in: defaults)
        all = saved.load() ?? []
    }

    /// Отдельное хранилище для тестов.
    init(suiteName: String) { self.init(defaults: UserDefaults(suiteName: suiteName) ?? .standard) }

    private func others(than query: String) -> [SearchHistoryEntry] {
        all.filter { $0.query.lowercased() != query.lowercased() }
    }

    /// Повторный запрос поднимается наверх и берёт новое написание.
    public func add(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        all = Array(([SearchHistoryEntry(query: text)] + others(than: text)).prefix(Self.capacity))
    }

    public func remove(_ query: String) { all = others(than: query) }
    public func clear() { all = [] }
}
