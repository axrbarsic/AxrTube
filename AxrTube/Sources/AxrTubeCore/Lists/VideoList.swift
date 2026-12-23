import Foundation

extension [Video] {
    /// Ролики, которых ещё нет в списке, каждый по одному разу.
    func new(comparedTo shown: [Video] = []) -> [Video] {
        var seen = Set(shown.map(\.id))
        return filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }

    /// Те же ролики в том же порядке, но с датами из `dated`.
    func takingDates(from dated: [Video]) -> [Video] {
        let known = VideoPublicationSortPolicy.metadataByVideoID(dated)
        return map { video in
            known[video.id].map { VideoPublicationSortPolicy.mergingPublicationMetadata(base: video, candidate: $0) } ?? video
        }
    }
}

/// Узнаёт точные даты роликов, у которых в ленте только «2 дня назад». На каждый ролик
/// уходит запрос, поэтому боевой режим обходится без этого.
@MainActor
final class DateLookup {
    private var task: Task<Void, Never>?

    func start(for videos: [Video], in catalog: any YouTubeCatalog, then show: @escaping @MainActor ([Video]) -> Void) {
        stop()
        guard PlaybackPolicy.current.allows(.enrichment), videos.contains(where: { $0.publishedAt == nil }) else { return }
        task = Task {
            let dated = await VideoPublicationDateEnricher.shared.enrich(videos) { try? await catalog.publicationDate(of: $0) }
            if !Task.isCancelled { show(dated) }
        }
    }

    func stop() { task?.cancel() }
    deinit { task?.cancel() }
}

/// Убирает из открытых списков ролик, который пользователь попросил больше не показывать.
@MainActor
final class HiddenVideoWatch {
    private nonisolated(unsafe) let token: any NSObjectProtocol

    init(_ remove: @escaping @MainActor (_ id: String) -> Void) {
        token = NotificationCenter.default.addObserver(forName: .hideVideoFromFeed, object: nil, queue: .main) { note in
            guard let id = note.userInfo?["videoId"] as? String else { return }
            MainActor.assumeIsolated { remove(id) }
        }
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}
