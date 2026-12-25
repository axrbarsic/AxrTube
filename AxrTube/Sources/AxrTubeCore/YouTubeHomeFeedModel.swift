import Foundation
import Observation

/// A topic chip on the Home feed. "Все" is the personalised Home; the others
/// are real YouTube destination feeds, not locally invented categories.
public enum YouTubeHomeChip: String, CaseIterable, Identifiable, Sendable {
    case all, music, gaming, news, live, sports

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "Все"
        case .music: "Музыка"
        case .gaming: "Видеоигры"
        case .news: "Новости"
        case .live: "Трансляции"
        case .sports: "Спорт"
        }
    }

    /// Лента раздела; у «Все» её нет, это сама Главная.
    var feed: YouTubeFeed? { YouTubeFeed(rawValue: rawValue) }
}

/// Home displays videos in the order of the service response.
/// A refresh keeps the previous page visible until the replacement
/// arrives. Pagination never delays a first page that already has results.
@MainActor
@Observable
public final class YouTubeHomeFeedModel {
    public private(set) var videos: [Video] = []
    public private(set) var chip: YouTubeHomeChip = .all
    public private(set) var isLoading = false
    public private(set) var isLoadingMore = false
    public private(set) var errorMessage: String?
    public private(set) var didFailLoadingMore = false
    public private(set) var loadedAt: Date?
    /// Only an explicit reload should send the viewport back to the top.
    public private(set) var replacementID = 0

    /// На экране лента прошлого раза, свежая ещё не пришла.
    public private(set) var showsSaved = false
    /// Пока листают сохранённую ленту, свежая ждёт возврата наверх: ролики не должны меняться под пальцем.
    public var isBrowsing = false {
        didSet {
            guard !isBrowsing, let page = waiting else { return }
            show(page)
        }
    }

    private var waiting: Page?
    private var cursor = PageCursor()
    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private var pendingRefreshCompletion: AsyncStream<Void>.Continuation?
    private var moreTask: Task<Void, Never>?
    private var hasAuth = false
    private var authGeneration: UInt64?
    private let api: any YouTubeCatalog
    private let shelf: FeedShelf?
    private var owner = FeedShelf.Owner(.signedOut(generation: 0))

    /// Bound the work when continuation pages contain only duplicates.
    private nonisolated static let maxPagesPerContinuation = 3

    public init(api: any YouTubeCatalog, shelf: FeedShelf? = nil) {
        (self.api, self.shelf) = (api, shelf)
    }

    public var hasMore: Bool { cursor.next != nil }

    /// Regular videos in service order.
    public var regularVideos: [Video] { videos.filter { !$0.isShort } }
    /// Shorts returned inside Home, shown as YouTube's Shorts shelf.
    public var shorts: [Video] { videos.filter(\.isShort) }

    // MARK: Auth

    public func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async {
        if let current = authGeneration, snapshot.generation <= current { return }
        authGeneration = snapshot.generation
        let signedIn = snapshot.accessToken != nil
        let changed = signedIn != hasAuth
        hasAuth = signedIn
        if changed { clear() }
        owner = FeedShelf.Owner(snapshot)
        await api.applyAuthSnapshot(snapshot)
        guard authGeneration == snapshot.generation else { return }
        await showSaved()
        guard authGeneration == snapshot.generation else { return }
        // Ключ ещё обновляется: без него пришла бы чужая, гостевая лента.
        if showsSaved, owner.awaitsKey { return }
        if loadedAt == nil && !isLoading { load() }
    }

    // MARK: Loading

    public func select(_ newChip: YouTubeHomeChip) {
        guard newChip != chip else { return }
        chip = newChip
        clear()
        load()
        Task { await showSaved() }
    }

    private func showSaved() async {
        guard let shelf, videos.isEmpty, loadedAt == nil else { return }
        let owner = owner, chip = chip
        let saved = await shelf.videos("home-\(chip.rawValue)", of: owner)
        guard owner == self.owner, chip == self.chip, videos.isEmpty, loadedAt == nil, !saved.isEmpty else { return }
        (videos, showsSaved) = (saved, true)
    }

    private func show(_ page: Page) {
        videos = page.videos.new()
        cursor = PageCursor(startingAt: page.next)
        (waiting, showsSaved, loadedAt) = (nil, false, Date())
    }

    /// Starts a fresh first page. Keeps the current feed visible until the
    /// response arrives, then replaces it atomically.
    public func load() {
        startReload(scrollsToTop: true)
    }

    private func startReload(scrollsToTop: Bool, completion: AsyncStream<Void>.Continuation? = nil) {
        generation &+= 1
        let gen = generation
        loadTask?.cancel()
        pendingRefreshCompletion?.finish()
        pendingRefreshCompletion = completion
        moreTask?.cancel()
        isLoadingMore = false
        didFailLoadingMore = false
        errorMessage = nil
        isLoading = true
        let chip = chip
        let api = api, owner = owner, epoch = shelf?.currentEpoch ?? 0, began = Date()
        loadTask = Task { [weak self] in
            defer { completion?.finish() }
            let result = await Self.fetchFirstPage(chip: chip, api: api)
            guard let self, !Task.isCancelled, gen == self.generation else { return }
            self.pendingRefreshCompletion = nil
            self.isLoading = false
            FeedJournal.note("home-\(chip.rawValue)", since: began, result.map(\.videos.count), onScreen: self.videos.count)
            switch result {
            case .success(let page):
                self.shelf?.save(page.videos.new(), as: "home-\(chip.rawValue)", of: owner, epoch: epoch)
                if self.showsSaved, self.isBrowsing { self.waiting = page; return }
                self.show(page)
                if scrollsToTop { self.replacementID &+= 1 }
            case .failure:
                self.errorMessage = self.videos.isEmpty
                    ? "Не удалось загрузить ленту. Проверьте подключение."
                    : "Нет подключения к сети"
            }
        }
    }

    /// Keep the system spinner until this request completes or a newer one
    /// takes over, even if the superseded transport takes time to cancel.
    public func refresh() async {
        let (signal, completion) = AsyncStream<Void>.makeStream()
        startReload(scrollsToTop: true, completion: completion)
        var iterator = signal.makeAsyncIterator()
        _ = await iterator.next()
    }

    public func refreshIfStale(threshold: TimeInterval = 30 * 60, now: Date = Date()) {
        guard !isLoading, !isLoadingMore, waiting == nil, !(showsSaved && owner.awaitsKey) else { return }
        if loadedAt.map({ now.timeIntervalSince($0) > threshold }) ?? true {
            startReload(scrollsToTop: false)
        }
    }

    public func loadMore() {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        didFailLoadingMore = false
        let gen = generation
        let (api, chip, known, start) = (api, chip, videos, cursor)
        moreTask = Task { [weak self] in
            do {
                let page = try await Self.fetchContinuation(
                    of: chip, after: start, known: known, api: api
                )
                guard let self, !Task.isCancelled, gen == self.generation else { return }
                self.isLoadingMore = false
                self.videos += page.videos.new(comparedTo: self.videos)
                self.cursor = page.cursor
            } catch {
                guard let self, !Task.isCancelled, gen == self.generation else { return }
                self.isLoadingMore = false
                self.didFailLoadingMore = true
            }
        }
    }

    public func remove(videoID: String) {
        videos.removeAll { $0.id == videoID }
        guard let shelf else { return }
        shelf.save(videos, as: "home-\(chip.rawValue)", of: owner, epoch: shelf.currentEpoch)
    }

    private func clear() {
        generation &+= 1
        loadTask?.cancel()
        pendingRefreshCompletion?.finish()
        pendingRefreshCompletion = nil
        moreTask?.cancel()
        (videos, showsSaved, waiting) = ([], false, nil)
        cursor = PageCursor()
        loadedAt = nil
        errorMessage = nil
        isLoading = false
        isLoadingMore = false
        didFailLoadingMore = false
    }

    // MARK: Fetching

    private typealias Page = (videos: [Video], next: String?)

    private nonisolated static func page(
        of chip: YouTubeHomeChip, after next: String?, api: any YouTubeCatalog
    ) async throws -> Page {
        let page: Page
        if let feed = chip.feed {
            let answer = try await api.page(of: feed, after: next)
            page = (answer.videos, answer.nextPageToken)
        } else {
            let shelves = try await api.homeShelves(after: next)
            page = (shelves.flatMap(\.videos), shelves.compactMap(\.nextPageToken).last)
        }
        try Task.checkCancellation()
        return page
    }

    private nonisolated static func fetchFirstPage(
        chip: YouTubeHomeChip, api: any YouTubeCatalog
    ) async -> Result<Page, Error> {
        do { return .success(try await page(of: chip, after: nil, api: api)) } catch { return .failure(error) }
    }

    /// Страницы из одних повторов пропускаются, но не больше `maxPagesPerContinuation` за раз.
    private nonisolated static func fetchContinuation(
        of chip: YouTubeHomeChip, after start: PageCursor, known: [Video], api: any YouTubeCatalog
    ) async throws -> (videos: [Video], cursor: PageCursor) {
        var cursor = start
        for _ in 0..<maxPagesPerContinuation {
            guard let next = cursor.next else { break }
            let page = try await page(of: chip, after: next, api: api)
            cursor.move(to: page.next)
            let fresh = page.videos.new(comparedTo: known)
            if !fresh.isEmpty { return (fresh, cursor) }
        }
        return ([], cursor)
    }
}
