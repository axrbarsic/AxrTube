import Foundation

/// Ленты, добавленные по ссылке. Хранятся только на этом устройстве.
public actor RSSFeedStore {
    public static let shared = RSSFeedStore(defaults: .standard)

    /// Ключ записи — идентификатор ленты строкой, так она лежит в настройках.
    private var saved: [String: RSSFeedInfo] { didSet { storage.save(saved) } }
    private let storage: SavedValue<[String: RSSFeedInfo]>

    private init(defaults: UserDefaults) {
        storage = SavedValue("axr_rss_feeds", in: defaults)
        saved = storage.load() ?? [:]
    }

    /// Отдельное хранилище для тестов.
    init(suiteName: String) { self.init(defaults: UserDefaults(suiteName: suiteName) ?? .standard) }

    /// Недавно добавленные сверху.
    public var feeds: [RSSFeedInfo] { saved.values.sorted { $1.addedAt < $0.addedAt } }

    /// `false`, если лента с такой ссылкой уже есть.
    @discardableResult
    public func add(_ feed: RSSFeedInfo) -> Bool {
        if saved.values.contains(where: { $0.feedURL == feed.feedURL }) { return false }
        saved[feed.id.uuidString] = feed
        return true
    }

    public func remove(_ id: UUID) { saved[id.uuidString] = nil }

    public func setActive(_ id: UUID, to isActive: Bool) { saved[id.uuidString]?.isActive = isActive }
}
