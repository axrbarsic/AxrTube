import Foundation

/// Порция роликов из ответа YouTube: лента, полка или страница.
public struct VideoGroup: Identifiable, Sendable {
    public enum Layout: Sendable { case grid, row }

    public let id: UUID
    public var title: String?
    public var videos: [Video]
    /// Чем запросить продолжение; `nil`, когда оно закончилось.
    public var nextPageToken: String?
    public var layout: Layout

    public init(id: UUID = UUID(), title: String? = nil, videos: [Video] = [],
                nextPageToken: String? = nil, layout: Layout = .grid) {
        (self.id, self.title, self.videos) = (id, title, videos)
        (self.nextPageToken, self.layout) = (nextPageToken, layout)
    }
}

/// Плейлист в списке: сами ролики загружаются отдельно.
public struct PlaylistInfo: Identifiable, Codable, Sendable {
    public let id: String
    public var title: String
    public var videoCount: Int?
    public var thumbnailURL: URL?

    public init(id: String, title: String, videoCount: Int? = nil, thumbnailURL: URL? = nil) {
        (self.id, self.title, self.videoCount, self.thumbnailURL) = (id, title, videoCount, thumbnailURL)
    }
}
