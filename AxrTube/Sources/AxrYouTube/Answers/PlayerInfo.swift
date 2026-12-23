import Foundation

/// Всё, что нужно плееру: описание ролика и адреса потоков.
public struct PlayerInfo: Sendable {
    public let video: Video
    public let formats: [VideoFormat]
    public let hlsURL: URL?
    public let dashURL: URL?
    public let captionTracks: [CaptionTrack]
    public let trackingURLs: PlaybackTrackingURLs?
    public let endCards: [EndCard]

    package init(
        video: Video, formats: [VideoFormat], hlsURL: URL? = nil, dashURL: URL? = nil,
        captionTracks: [CaptionTrack] = [], trackingURLs: PlaybackTrackingURLs? = nil, endCards: [EndCard] = []
    ) {
        self.video = video
        self.formats = formats
        self.hlsURL = hlsURL
        self.dashURL = dashURL
        self.captionTracks = captionTracks
        self.trackingURLs = trackingURLs
        self.endCards = endCards
    }

    /// Готовый файл со звуком и картинкой. От раздельных дорожек он отличается тем,
    /// что в его типе названы сразу два кодека.
    public var bestMuxedDownloadURL: URL? {
        formats.filter { $0.url != nil && $0.mimeType.hasPrefix("video/mp4") && $0.mimeType.contains(", ") }
            .max { ($0.bitrate ?? 0) < ($1.bitrate ?? 0) }?.url
    }
}

/// Адреса, обращение к которым заносит просмотр в историю YouTube.
public struct PlaybackTrackingURLs: Sendable {
    /// Вызывается один раз, когда ролик начал играть.
    public let playbackURL: URL
    /// Вызывается для каждого просмотренного отрезка.
    public let watchtimeURL: URL

    package init(playbackURL: URL, watchtimeURL: URL) {
        self.playbackURL = playbackURL
        self.watchtimeURL = watchtimeURL
    }
}

/// Карточка поверх последних секунд ролика. Размеры и место даны в процентах от
/// плеера, время — в миллисекундах от начала.
public struct EndCard: Sendable, Identifiable, Codable {
    public enum Style: String, Sendable, Codable {
        case video = "VIDEO", playlist = "PLAYLIST", channel = "CHANNEL", subscribe = "SUBSCRIBE", link = "LINK", unknown
    }

    public let id: String
    public let style: Style
    /// Есть только у карточек с роликом.
    public let videoId: String?
    public let title: String
    public let thumbnailURL: URL?
    public let left: Double
    public let top: Double
    public let width: Double
    /// Отношение ширины к высоте.
    public let aspectRatio: Double
    public let startMs: Int
    public let endMs: Int
}
