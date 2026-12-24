import AxrTubeCore
import Foundation

/// Пока телефон на бесплатном Wi-Fi, заранее качает звук новинок с каналов, на которые подписан пользователь.
@MainActor
final class FreshDownloads {
    static let shared = FreshDownloads()

    private let service: SavedStreamService
    private let library: PinnedStreamLibrary
    private let news: SubscriptionNews
    private let handled: SavedValue<[String]>
    private let isFree: () -> Bool
    private var checkedAt: Date?

    private static let interval: TimeInterval = 30 * 60
    private static let pages = 6, handledLimit = 3000
    /// Меньше этого свободно на телефоне — новинки подождут.
    private static let freeSpace: Int64 = 5 << 30

    init(service: SavedStreamService = .shared, library: PinnedStreamLibrary = .shared,
         news: SubscriptionNews = .shared, defaults: UserDefaults = .standard,
         isFree: @escaping () -> Bool = { NetworkPathObserver.shared.wifi == .free }) {
        (self.service, self.library, self.news, self.isFree) = (service, library, news, isFree)
        handled = SavedValue("axr.news.downloads.handled.v1", in: defaults)
    }

    /// Работает, пока приложение живо, в том числе когда оно играет в фоне.
    func watch(_ catalog: any YouTubeCatalog, settings: @escaping () -> AppSettings, auth: @escaping () -> AuthSessionSnapshot) async {
        while !Task.isCancelled {
            await run(catalog, settings: settings(), as: auth())
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func run(_ catalog: any YouTubeCatalog, settings: AppSettings, as snapshot: AuthSessionSnapshot, now: Date = Date()) async {
        for id in library.staleNews(playing: service.playingID, now: now) { await library.remove(id) }
        guard settings.newsAutoDownload, isFree() else { return }
        service.resume()
        if let checkedAt, now.timeIntervalSince(checkedAt) < Self.interval { return }
        guard hasRoom else { service.warn(.newsPaused); return }
        guard let videos = await recent(catalog, as: snapshot, now: now) else { return }
        checkedAt = now
        news.receive(videos, isAccount: snapshot.accessToken != nil, now: now)

        var done = handled.load() ?? []
        let known = Set(done).union(library.entries.map(\.videoId))
        let chosen = FreshVideoPick.choose(from: videos, handled: known, skippedChannels: Set(settings.newsSkippedChannels.keys),
                                           kept: library.news.count, now: now)
        // Последний добавленный встаёт в очередь первым, поэтому начинаем со старых.
        for video in chosen.reversed() where !Task.isCancelled {
            if let state = await VideoStateStore.shared.state(for: video.id), state.isCompleted || state.watchedFraction > 0.5 { continue }
            await service.keepNews(video)
            if library.entry(video.id) != nil { done.append(video.id) }
        }
        handled.save(Array(done.suffix(Self.handledLimit)))
        service.resume()
    }

    /// `nil`, если спросить не удалось: тогда попробуем через минуту.
    private func recent(_ catalog: any YouTubeCatalog, as snapshot: AuthSessionSnapshot, now: Date) async -> [Video]? {
        guard snapshot.accessToken != nil else {
            // Ключ аккаунта ещё обновляется: подписки гостя тут ни при чём.
            guard !snapshot.isSignedIn else { return nil }
            return await LocalSubscriptionFeedService.shared.fetchFeed(api: catalog)
        }
        await catalog.applyAuthSnapshot(snapshot)
        var videos: [Video] = [], next: String?
        for _ in 0..<Self.pages {
            guard let page = try? await catalog.page(of: .subscriptions, after: next) else { return videos.isEmpty ? nil : videos }
            videos += page.videos
            next = page.nextPageToken
            guard next != nil, page.videos.contains(where: { FreshVideoPick.isFresh($0, now: now) }) else { break }
        }
        return videos
    }

    private var hasRoom: Bool {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
        return free.map { Int64($0) > Self.freeSpace } ?? true
    }
}
