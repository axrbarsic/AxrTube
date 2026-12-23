import Foundation

/// Тихо заглядывает в подписки, когда приложение открыли: точка на вкладке должна появиться сама.
@MainActor
public final class SubscriptionNewsCheck {
    public static let shared = SubscriptionNewsCheck()

    private let news: SubscriptionNews
    private var checkedAt: Date?
    private var running: Task<[Video], Never>?
    public static let interval: TimeInterval = 15 * 60

    public init(news: SubscriptionNews = .shared) { self.news = news }

    /// Верхняя страница подписок или пусто, если проверять рано или нельзя.
    @discardableResult
    public func run(_ catalog: any YouTubeCatalog, as snapshot: AuthSessionSnapshot, now: Date = Date()) async -> [Video] {
        // Подписки гостя собираются из каждого канала отдельно: ради точки это слишком дорого.
        guard snapshot.accessToken != nil else { return [] }
        if let running { return await running.value }
        if let checkedAt, now.timeIntervalSince(checkedAt) < Self.interval { return [] }
        let work = Task { [news] () -> [Video] in
            await catalog.applyAuthSnapshot(snapshot)
            guard let page = try? await catalog.page(of: .subscriptions, after: nil), !page.videos.isEmpty else { return [] }
            news.receive(page.videos, isAccount: true, now: now)
            return page.videos
        }
        running = work
        let videos = await work.value
        running = nil
        if !videos.isEmpty { checkedAt = now }
        return videos
    }
}
