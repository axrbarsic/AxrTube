#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore

/// Что открыть: адрес уже нашёл экран.
public struct EmbeddedSource: Sendable {
    public var id: String
    public var url: URL
    /// Звук отдельным файлом: так лежит скачанное видео.
    public var sound: URL?
    /// Адрес подписан для этого клиента, чужой User-Agent YouTube отклоняет.
    public var agent: String
    public var isHLS: Bool
    /// Записанный ролик из сети: его можно хранить в кэше просмотра.
    public var keeps: Bool
    /// Играть только то, что осталось в кэше.
    public var isOffline: Bool
    public var title: String
    public var channel: String
    public var artwork: URL?
    public var start: TimeInterval
    public var duration: TimeInterval

    public init(id: String, url: URL, sound: URL? = nil, agent: String, isHLS: Bool, keeps: Bool, isOffline: Bool = false,
                title: String = "", channel: String = "", artwork: URL? = nil, start: TimeInterval = 0, duration: TimeInterval = 0) {
        (self.id, self.url, self.sound, self.agent, self.isHLS) = (id, url, sound, agent, isHLS)
        (self.keeps, self.isOffline, self.title, self.channel) = (keeps, isOffline, title, channel)
        (self.artwork, self.start, self.duration) = (artwork, start, duration)
    }

    var headers: [String: String] {
        ["User-Agent": agent, "Origin": "https://www.youtube.com", "Referer": "https://www.youtube.com/"]
    }

    /// Дорожка из прямого файла: AVPlayer сам скачал бы его целиком и мимо кэша.
    var directSound: CombatAudioTrack? {
        guard keeps, !isHLS, DirectFileHLS.isFile(url), let itag = DirectFileHLS.itag(of: url),
              Self.isSound(url) else { return nil }
        return CombatAudioTrack(url: url, key: "file\(itag)")
    }

    private static func isSound(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "mime" }?.value?.hasPrefix("audio/") == true
    }
}

extension EmbeddedSource {
    /// Адрес прокси с кэшем; `nil` — играть напрямую.
    func proxied(maxHeight: Int?, startAt: TimeInterval) async -> URL? {
        let sound = directSound
        guard keeps, isHLS || sound != nil else { return nil }
        return await HLSCachingProxy.shared.startSession(
            videoID: id, masterURL: url, headers: headers, preferredMaxHeight: maxHeight,
            audioOnly: sound != nil, cacheOnly: isOffline, direct: sound, startAt: startAt
        )
    }

    @MainActor func directItem() async throws -> AVPlayerItem {
        guard url.isFileURL else {
            return AVPlayerItem(asset: AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers]))
        }
        guard let sound else { return AVPlayerItem(asset: Self.file(url, "audio/mp4")) }
        // Картинка и звук лежат порознь, а плееру нужен один ролик.
        let film = AVMutableComposition()
        for (file, type, kind) in [(url, "video/mp4", AVMediaType.video), (sound, "audio/mp4", .audio)] {
            guard let track = try await Self.file(file, type).loadTracks(withMediaType: kind).first else { continue }
            var range = try await track.load(.timeRange)
            if duration > 0, range.duration.seconds > duration + 2 { range.duration = CMTime(seconds: duration, preferredTimescale: 600) }
            try film.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(range, of: track, at: .zero)
        }
        return AVPlayerItem(asset: film)
    }

    /// Тип назван явно: по имени файла система его не узнаёт.
    private static func file(_ url: URL, _ type: String) -> AVURLAsset {
        AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: type])
    }
}
#endif
