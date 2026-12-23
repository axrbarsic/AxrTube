import Foundation
import Observation

/// Страница канала: шапка и ролики, новые сверху.
@MainActor @Observable
public final class ChannelPageModel {
    public private(set) var channel: Channel?
    public private(set) var videos: [Video] = []

    private var requested: String?
    private var cursor = PageCursor()
    private let loader = ListLoader()
    private let dates = DateLookup()
    private let catalog: any YouTubeCatalog
    @ObservationIgnored private var hidden: HiddenVideoWatch?

    public init(catalog: any YouTubeCatalog = InnerTubeAPI()) {
        self.catalog = catalog
        hidden = HiddenVideoWatch { [weak self] id in self?.videos.removeAll { $0.id == id } }
    }

    public var canLoadMore: Bool { cursor.next != nil }
    public var isLoading: Bool { loader.stage != nil }
    public var error: (any Error)? { loader.failure }

    /// Повторный показ того же канала, например после ролика, ничего не загружает заново.
    public func open(_ id: String) {
        guard requested != id || (channel == nil && loader.stage == nil) else { return }
        (requested, channel, videos, cursor) = (id, nil, [], PageCursor())
        load(id)
    }

    /// Прежняя страница остаётся на экране, пока не придёт новая.
    public func refresh() async {
        if let requested { await load(requested).value }
    }

    @discardableResult
    private func load(_ id: String) -> Task<Void, Never> {
        dates.stop()
        return loader.start(.first) { [self] in
            let answer = try await catalog.channel(id)
            try Task.checkCancellation()
            channel = answer.channel
            show(answer.videos.videos.new())
            cursor = PageCursor(startingAt: answer.videos.nextPageToken)
        }
    }

    public func loadMore() {
        guard let id = channel?.id, let next = cursor.next, !isLoading else { return }
        loader.start(.more) { [self] in
            let page = try await retrying("канал") { try await catalog.channelVideos(id, after: next) }
            try Task.checkCancellation()
            show(videos + page.videos.new(comparedTo: videos))
            cursor.move(to: page.nextPageToken)
        }
    }

    private func show(_ list: [Video]) {
        videos = VideoPublicationSortPolicy.sorted(list, for: .channel)
        dates.start(for: videos, in: catalog) { [weak self] dated in
            guard let self else { return }
            videos = VideoPublicationSortPolicy.sorted(videos.takingDates(from: dated), for: .channel)
        }
    }
}
