import Foundation
import Observation

/// Лента, которая листается страницами: подписки, история, Shorts или плейлисты.
/// У гостя подписки собираются из каналов, на которые он подписан на этом устройстве.
@MainActor @Observable
public final class FeedModel {
    public enum Kind: Sendable {
        case subscriptions, history, shorts, playlists

        var needsAccount: Bool { self == .history || self == .playlists }
    }

    public let kind: Kind
    public private(set) var videos: [Video] = []
    /// Выключенная история не запрашивается и не показывается.
    public var isAllowed = true { didSet { if !isAllowed { clear() } } }

    private var cursor = PageCursor()
    private var account = AccountWatch()
    private let loader = ListLoader()
    private let dates = DateLookup()
    private let catalog: any YouTubeCatalog
    private let followed: LocalSubscriptionFeedService
    @ObservationIgnored private var hidden: HiddenVideoWatch?

    private static let firstPageLimit = Duration.seconds(20)
    /// Сколько страниц подряд листать, если показать на них нечего.
    private static let pagesInRow = 5

    public init(_ kind: Kind, catalog: any YouTubeCatalog, followed: LocalSubscriptionFeedService = .shared) {
        (self.kind, self.catalog, self.followed) = (kind, catalog, followed)
        hidden = HiddenVideoWatch { [weak self] id in self?.videos.removeAll { $0.id == id } }
    }

    // MARK: Состояние

    public var isLoading: Bool { loader.stage == .first }
    public var isLoadingMore: Bool { loader.stage == .more }
    public var error: (any Error)? { loader.failure }
    public var hasMore: Bool { cursor.next != nil }
    public var canLoadMore: Bool { hasMore && loader.stage == nil }

    private var canRead: Bool { isAllowed && (!kind.needsAccount || account.isSignedIn) }

    private func clear() {
        loader.stop()
        dates.stop()
        (videos, cursor) = ([], PageCursor())
    }

    // MARK: Первая страница

    /// Экран показан или сменился аккаунт. Чужие ролики исчезают сразу, до ответа сети.
    public func open(as snapshot: AuthSessionSnapshot) async {
        if let change = account.accept(snapshot) {
            if change != .none { clear() }
            await catalog.applyAuthSnapshot(snapshot)
            guard !Task.isCancelled, account.generation == snapshot.generation else { return }
        }
        if videos.isEmpty, loader.stage == nil, loader.failure == nil { load(asked: false) }
    }

    /// Прежние ролики остаются на экране, пока не придут новые.
    public func refresh() async { await load(asked: true)?.value }

    @discardableResult
    private func load(asked: Bool) -> Task<Void, Never>? {
        guard canRead else { return nil }
        dates.stop()
        return loader.start(.first) { [self] in
            let page = if kind == .subscriptions, !account.hasKey {
                try await followedChannels(again: asked)
            } else {
                try await within(Self.firstPageLimit) { [kind, catalog] in try await Self.page(kind, after: nil, in: catalog) }
            }
            try Task.checkCancellation()
            videos = inOrder(page.videos.new())
            cursor = PageCursor(startingAt: page.nextPageToken)
            findDates(reordering: true)
        }
    }

    private nonisolated static func page(_ kind: Kind, after next: String?, in catalog: any YouTubeCatalog) async throws -> VideoGroup {
        switch kind {
        case .subscriptions: try await catalog.page(of: .subscriptions, after: next)
        case .history: try await catalog.page(of: .history, after: next)
        case .shorts: try await catalog.page(of: .shorts, after: next)
        case .playlists: VideoGroup(videos: try await catalog.playlists().map(\.card))
        }
    }

    /// Каналы опрашиваются по очереди, у каждого свой срок, поэтому общего срока здесь нет.
    private func followedChannels(again: Bool) async throws -> VideoGroup {
        let answer = try await followed.load(api: catalog, forceRefresh: again)
        try Task.checkCancellation()
        if !answer.failures.isEmpty { loader.report(LocalSubscriptionRefreshFailure(failedChannels: answer.failures.count)) }
        return VideoGroup(videos: answer.videos)
    }

    // MARK: Продолжение

    /// Новые страницы только дописываются: список под пальцем не должен перестраиваться.
    public func loadMore() {
        guard canLoadMore else { return }
        loader.start(.more) { [self] in
            var foundNothing = true
            for _ in 0..<Self.pagesInRow {
                guard let next = cursor.next else { break }
                let page = try await retrying("лента") { try await Self.page(kind, after: next, in: catalog) }
                try Task.checkCancellation()
                let fresh = page.videos.new(comparedTo: videos)
                videos += fresh
                cursor.move(to: page.nextPageToken)
                if !fresh.isEmpty { foundNothing = false }
                // Страница из одних Shorts может быть скрыта целиком, и лента перестала бы листаться.
                if fresh.contains(where: { kind == .shorts || !$0.isShort }) { break }
            }
            if foundNothing { cursor = PageCursor() }
            findDates(reordering: false)
        }
    }

    // MARK: Даты

    private func inOrder(_ videos: [Video]) -> [Video] {
        kind == .subscriptions ? VideoPublicationSortPolicy.sorted(videos, for: .subscriptions) : videos
    }

    private func findDates(reordering: Bool) {
        guard kind == .subscriptions || kind == .history else { return }
        dates.start(for: videos, in: catalog) { [weak self] dated in
            guard let self else { return }
            videos = videos.takingDates(from: dated)
            if reordering { videos = inOrder(videos) }
        }
    }
}

private extension PlaylistInfo {
    /// Плейлист среди роликов узнают по тому, что оба идентификатора совпадают.
    var card: Video {
        Video(id: id, title: title, channelTitle: videoCount.map { "Роликов: \($0)" } ?? "", thumbnailURL: thumbnailURL, playlistId: id)
    }
}
