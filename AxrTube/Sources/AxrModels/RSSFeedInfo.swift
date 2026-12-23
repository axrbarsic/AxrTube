import Foundation

/// Лента, которую добавили по ссылке.
public struct RSSFeedInfo: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public let feedURL: URL
    public var isActive: Bool
    public var addedAt: Date

    public init(id: UUID = UUID(), title: String, feedURL: URL, isActive: Bool = true, addedAt: Date = Date()) {
        (self.id, self.title, self.feedURL) = (id, title, feedURL)
        (self.isActive, self.addedAt) = (isActive, addedAt)
    }

    // Лента канала YouTube: один адрес, канал указан параметром.
    private static let channelFeed = "https://www.youtube.com/feeds/videos.xml"

    public static func feedURL(for channelId: String) -> URL? {
        URL(string: "\(channelFeed)?channel_id=\(channelId)")
    }

    public static func channelId(from url: URL) -> String? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let id = parts.queryItems?.first { $0.name == "channel_id" }?.value
        parts.query = nil
        parts.scheme = "https"
        return parts.string == channelFeed ? id : nil
    }
}
