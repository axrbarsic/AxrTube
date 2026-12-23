import Foundation

/// Один вариант дорожки, который предлагает YouTube.
public struct VideoFormat: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var itag: Int?
    public var label: String
    public var width: Int
    public var height: Int
    public var fps: Int
    public var mimeType: String
    public var url: URL?
    public var bitrate: Int?
    public var audioTrackID: String?
    public var audioTrackName: String?
    public var audioIsDefault = false

    public init(id: UUID = UUID(), itag: Int? = nil, label: String, width: Int, height: Int, fps: Int,
                mimeType: String, url: URL? = nil, bitrate: Int? = nil) {
        (self.id, self.itag, self.label) = (id, itag, label)
        (self.width, self.height, self.fps) = (width, height, fps)
        (self.mimeType, self.url, self.bitrate) = (mimeType, url, bitrate)
    }

    /// Частота пишется, только если она выше обычной: «1080p60», но «1080p».
    public var qualityLabel: String { fps > 30 ? "\(height)p\(fps)" : "\(height)p" }

    /// Метка в описании формата → название кодека. Контейнер идёт последним:
    /// он подходит, только когда сам кодек не назван.
    private static let codecs = [
        ("avc1", "H.264"), ("vp09", "VP9"), ("av01", "AV1"), ("hvc1", "HEVC"), ("hev1", "HEVC"),
        ("mp4", "mp4"), ("webm", "webm"),
    ]

    public var codecShortLabel: String {
        Self.codecs.first { mimeType.contains($0.0) }?.1 ?? ""
    }
}
