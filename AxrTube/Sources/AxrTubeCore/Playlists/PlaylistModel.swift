import Foundation
import Observation

/// Ролики плейлиста в его собственном порядке. Один ролик может стоять в нём дважды,
/// поэтому строку определяет место, а не идентификатор.
@MainActor @Observable
public final class PlaylistModel {
    public let id: String
    public private(set) var videos: [Video] = []

    private var cursor = PageCursor()
    /// Место следующего ролика. Скрытые ролики свои места не освобождают.
    private var nextPlace = 0
    private let loader = ListLoader()
    private let dates = DateLookup()
    private let catalog: any YouTubeCatalog
    private let queue: CurrentQueueStore
    @ObservationIgnored private var hidden: HiddenVideoWatch?

    public init(id: String, catalog: any YouTubeCatalog, queue: CurrentQueueStore = .shared) {
        (self.id, self.catalog, self.queue) = (id, catalog, queue)
        hidden = HiddenVideoWatch { [weak self] id in self?.videos.removeAll { $0.id == id } }
    }

    public var isQueue: Bool { id == CurrentQueueStore.playlistID }
    public var isLoading: Bool { loader.stage != nil }
    public var error: (any Error)? { loader.failure }
    public var canLoadMore: Bool { cursor.next != nil && !isLoading }

    /// Очередь могла измениться, пока экран был закрыт, остальное загружается один раз.
    public func open() {
        if isQueue || videos.isEmpty, !isLoading { load() }
    }

    public func refresh() async { await load().value }

    /// После ошибки: продолжает с того же места или начинает заново.
    public func retry() {
        if canLoadMore { loadMore() } else { load() }
    }

    @discardableResult
    private func load() -> Task<Void, Never> {
        dates.stop()
        return loader.start(.first) { [self] in
            if isQueue {
                videos = await queue.remainingVideos(after: -1)
            } else {
                let page = try await retrying("плейлист") { try await catalog.playlistVideos(id, after: nil) }
                try Task.checkCancellation()
                (videos, nextPlace) = ([], 0)
                append(page)
                cursor = PageCursor(startingAt: page.nextPageToken)
            }
            findDates()
        }
    }

    public func loadMore() {
        guard let next = cursor.next, !isLoading else { return }
        loader.start(.more) { [self] in
            let page = try await retrying("плейлист") { try await catalog.playlistVideos(id, after: next) }
            try Task.checkCancellation()
            append(page)
            cursor.move(to: page.nextPageToken)
            findDates()
        }
    }

    private func append(_ page: VideoGroup) {
        videos += page.videos.enumerated().map { offset, video in
            var video = video
            (video.playlistId, video.playlistIndex) = (id, nextPlace + offset)
            return video
        }
        nextPlace += page.videos.count
    }

    private func findDates() {
        dates.start(for: videos, in: catalog) { [weak self] dated in
            guard let self else { return }
            videos = videos.takingDates(from: dated)
        }
    }
}
