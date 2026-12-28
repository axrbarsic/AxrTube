#if os(iOS) || os(macOS)
import AxrTubeCore
import Foundation

/// Кэш просмотра для экранов Flutter: сколько занято, предел, очистка и следующий ролик заранее.
public enum EmbeddedStreams {
    public static func size() async -> Int { Int(await StreamSegmentCache.shared.totalBytes()) }

    /// Скачано ли от ролика хоть что-нибудь.
    public static func has(_ video: String) async -> Bool {
        for name in [CombatAudioTrack.fileName, StreamSource.fileName] {
            if await StreamSegmentCache.shared.named(video: video, name: name) != nil { return true }
        }
        return false
    }

    /// Лежит ли на телефоне весь ролик: одна лёгкая дорожка или видео со звуком.
    public static func isWhole(_ video: String, sound: Bool) async -> Bool {
        let cache = StreamSegmentCache.shared
        if sound, let data = await cache.named(video: video, name: CombatAudioTrack.fileName),
           let track = try? JSONDecoder().decode(CombatAudioTrack.self, from: data),
           await HLSCachingProxy.shared.hasWholeRendition(track.key, video: video) { return true }
        guard let manifest = await PinnedStreamManifest.read(video, cache: cache) else { return false }
        return await manifest.state(video, cache: cache).1
    }

    public static func setLimit(megabytes: Int) async { await HLSCachingProxy.shared.setCacheCeiling(megabytes: megabytes) }
    public static func clear() async { await HLSCachingProxy.shared.clearCache() }

    /// Первая минута ролика. Отдельный файл со звуком и так открывается сразу.
    public static func prepare(_ source: EmbeddedSource, maxHeight: Int?) async {
        guard source.keeps, source.isHLS else { return }
        await HLSCachingProxy.shared.prefetchHead(videoID: source.id, masterURL: source.url, headers: source.headers, preferredMaxHeight: maxHeight)
    }
}
#endif
