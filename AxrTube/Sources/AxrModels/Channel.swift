import Foundation

/// Канал YouTube.
public struct Channel: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var title: String
    public var description: String?
    public var thumbnailURL: URL?
    /// Готовая подпись YouTube, например «1,2 млн подписчиков».
    public var subscriberCount: String?
    public var isSubscribed: Bool

    public init(id: String, title: String, description: String? = nil, thumbnailURL: URL? = nil,
                subscriberCount: String? = nil, isSubscribed: Bool = false) {
        (self.id, self.title, self.description) = (id, title, description)
        (self.thumbnailURL, self.subscriberCount, self.isSubscribed) = (thumbnailURL, subscriberCount, isSubscribed)
    }
}

/// Канал, на который подписались без аккаунта. Хранится только на устройстве.
public struct LocalChannel: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var title: String
    public var thumbnailURL: URL?
    public var addedAt = Date()

    public init(id: String, title: String, thumbnailURL: URL? = nil) {
        (self.id, self.title, self.thumbnailURL) = (id, title, thumbnailURL)
    }

    public func toChannel() -> Channel {
        Channel(id: id, title: title, thumbnailURL: thumbnailURL, isSubscribed: true)
    }
}
