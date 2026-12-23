import Foundation
import Observation

/// A video the user saved: segments of the stream cache or one ready file.
public struct PinnedStream: Codable, Identifiable, Equatable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public var title: String
    public var channelTitle: String
    public let thumbnailURL: URL?
    public let duration: Double
    public let pinnedAt: Date
    public var progress: Double
    public var isComplete: Bool
    public var bytes: Int64
    /// Saved under data saver: only the audio track is kept.
    public var audioOnly: Bool?
    /// Скачана заранее самая лёгкая дорожка; докачивается и в боевом режиме.
    public var lightAudio: Bool?
    /// Played to (almost) the end.
    public var watchedAt: Date?

    /// Ролик лежит одним файлом, а не сегментами кэша.
    public var file: SavedFile?

    /// Скачан сам, как новинка подписок: о нём не просили.
    public var fromNews: Bool?
    public var isFromNews: Bool { fromNews ?? false }

    public var isAudioOnly: Bool { audioOnly ?? false }
    public var isLightAudio: Bool { lightAudio ?? false }

    public var video: Video {
        Video(id: videoId, title: title, channelTitle: channelTitle, thumbnailURL: thumbnailURL, duration: duration)
    }
}

/// Saved videos. Pinning moves what is cached into permanent storage, so a
/// watched video is saved without downloading it again.
@MainActor
@Observable
public final class PinnedStreamLibrary {
    public static let shared = PinnedStreamLibrary(
        fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AxrPinnedStreams.json"),
        cache: .shared
    )

    public internal(set) var entries: [PinnedStream] = []
    package let files: SavedFileStore
    private let fileURL: URL
    package let cache: StreamSegmentCache
    private var mutations: [String: UUID] = [:]

    public init(fileURL: URL, cache: StreamSegmentCache, files: SavedFileStore = SavedFileStore()) {
        self.fileURL = fileURL
        self.files = files
        self.cache = cache
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([PinnedStream].self, from: data) {
            var seen = Set<String>()
            entries = stored.filter { seen.insert($0.videoId).inserted }
        }
    }

    public func entry(_ videoID: String) -> PinnedStream? {
        entries.first { $0.videoId == videoID }
    }

    public var pending: [String] {
        entries.filter { !$0.isComplete }.map(\.videoId)
    }

    /// То, что можно докачивать даже в боевом режиме.
    public var pendingLightAudio: [String] {
        entries.filter { !$0.isComplete && $0.isLightAudio }.map(\.videoId)
    }

    /// Saves to finish now: on a mobile network with «видео только по Wi-Fi»
    /// only sound-only saves continue.
    public func pending(onMobileNetwork: Bool, videoOverWiFiOnly: Bool) -> [String] {
        entries.filter { !$0.isComplete && (!onMobileNetwork || !videoOverWiFiOnly || $0.isAudioOnly) }.map(\.videoId)
    }

    public func markWatched(_ videoID: String) {
        guard let index = entries.firstIndex(where: { $0.videoId == videoID }), entries[index].watchedAt == nil else { return }
        entries[index].watchedAt = Date()
        save()
    }

    /// Marker the background completer reads: "1" = finish the audio only.
    public static let audioOnlyMarker = "pin-audio-only"
    static let lightMarkerValue = "light"

    @discardableResult
    public func pin(_ video: Video, progress _: Double, isComplete _: Bool, audioOnly: Bool = false, light: Bool = false, fromNews: Bool = false,
                    whileAuthorized: @MainActor () -> Bool = { true }) async -> Bool {
        guard whileAuthorized(), entry(video.id) == nil, mutations[video.id] == nil else { return false }
        let operation = UUID()
        mutations[video.id] = operation
        defer { if mutations[video.id] == operation { mutations[video.id] = nil } }
        guard await cache.pin(video.id), mutations[video.id] == operation,
              let pin = await cache.pinGeneration(video.id),
              mutations[video.id] == operation else { return false }
        let wroteMarker = light ? await markLight(video.id, pin: pin)
            : await cache.storeNamed(Data((audioOnly ? "1" : "0").utf8), video: video.id,
                                     name: Self.audioOnlyMarker, expectedPin: pin)
        let limited = fromNews ? await cache.storeNamed(Data("1".utf8), video: video.id, name: Self.freeNetworkMarker, expectedPin: pin) : true
        guard mutations[video.id] == operation else { return false }
        guard wroteMarker, limited, whileAuthorized() else {
            await cache.unpin(video.id)
            return false
        }
        var savedProgress = 0.0
        var complete = false
        if let manifest = await PinnedStreamManifest.read(video.id, cache: cache) {
            (savedProgress, complete) = await manifest.state(video.id, cache: cache)
        }
        let bytes = await cache.pinnedBytes(video.id)
        guard mutations[video.id] == operation else { return false }
        guard whileAuthorized() else { await cache.unpin(video.id); return false }
        let entry = PinnedStream(
            videoId: video.id, title: video.title, channelTitle: video.channelTitle,
            thumbnailURL: video.thumbnailURL, duration: video.duration ?? 0, pinnedAt: Date(),
            progress: Self.clamped(savedProgress, complete: complete), isComplete: complete, bytes: bytes,
            audioOnly: audioOnly || light, lightAudio: light ? true : nil, fromNews: fromNews ? true : nil
        )
        let updated = [entry] + entries
        do { try writeManifest(updated) } catch {
            await cache.unpin(video.id)
            return false
        }
        entries = updated
        return true
    }

    /// Недокачанное сохранение становится лёгким звуком. Скачанное раньше остаётся на диске.
    public func makeLight(_ videoID: String) async {
        guard let pin = await cache.pinGeneration(videoID), await markLight(videoID, pin: pin),
              let index = entries.firstIndex(where: { $0.videoId == videoID && !$0.isComplete }) else { return }
        (entries[index].audioOnly, entries[index].lightAudio, entries[index].progress) = (true, true, 0)
        save()
    }

    /// Прослушанное в боевом режиме идёт в зачёт: та же дорожка продолжается с того же места.
    private func markLight(_ videoID: String, pin: UUID) async -> Bool {
        if let heard = await cache.named(video: videoID, name: CombatAudioTrack.fileName) {
            _ = await cache.storeNamed(heard, video: videoID, name: CombatAudioTrack.pinnedFileName, expectedPin: pin)
        }
        return await cache.storeNamed(Data(Self.lightMarkerValue.utf8), video: videoID,
                                      name: Self.audioOnlyMarker, expectedPin: pin)
    }

    /// Entry checks and manifest replacement run without an actor suspension:
    /// an expired auto-delete cannot unlink a newly saved or active item.
    @discardableResult
    public func remove(_ videoID: String, expectedPin: Date? = nil,
                       whileAuthorized: @MainActor () -> Bool = { true }) async -> Bool {
        let existing = entry(videoID)
        guard whileAuthorized(), expectedPin == nil || existing?.pinnedAt == expectedPin,
              existing != nil || mutations[videoID] != nil else { return false }
        // A remote-only playlist entry does not establish ownership of an
        // unindexed directory on disk. An in-flight explicit pin does.
        let updated = entries.filter { $0.videoId != videoID }
        do { try writeManifest(updated) } catch { return false }
        let operation = UUID()
        mutations[videoID] = operation
        entries = updated
        if let file = existing?.file { files.remove(file) }
        await cache.unpin(videoID)
        if mutations[videoID] == operation { mutations[videoID] = nil }
        return true
    }

    /// Rechecks entries written by earlier builds, which counted segments but
    /// did not check the full master, audio, init files or the end marker.
    public func validateCompleted() async {
        for entry in entries where entry.isComplete && entry.file == nil {
            let manifest = await PinnedStreamManifest.read(entry.videoId, cache: cache)
            let (progress, complete) = await manifest?.state(entry.videoId, cache: cache) ?? (0, false)
            guard self.entry(entry.videoId)?.pinnedAt == entry.pinnedAt else { continue }
            if !complete { await update(entry.videoId, progress: progress, isComplete: false) }
        }
    }

    /// The pinned format belongs to the user's save, not to the current player.
    /// Only matching playback may supply provisional progress. A different
    /// viewing mode can still make the required on-disk renditions complete.
    public func updateFromPlayback(_ videoID: String, progress: Double, isComplete: Bool, audioOnlySession: Bool) async {
        guard let entry = entry(videoID), !entry.isComplete, let pin = await cache.pinGeneration(videoID),
              self.entry(videoID)?.pinnedAt == entry.pinnedAt else { return }
        guard audioOnlySession == entry.isAudioOnly || isComplete else { return }
        var measured = (audioOnlySession == entry.isAudioOnly ? progress : entry.progress, false)
        if isComplete, let manifest = await PinnedStreamManifest.read(videoID, cache: cache) {
            measured = await manifest.state(videoID, cache: cache)
        }
        guard let current = self.entry(videoID), current.pinnedAt == entry.pinnedAt, !current.isComplete else { return }
        await update(videoID, progress: measured.0, isComplete: measured.1, expectedPin: pin)
    }

    public func update(_ videoID: String, progress: Double, isComplete: Bool, expectedPin: UUID? = nil) async {
        if let expectedPin, await cache.pinGeneration(videoID) != expectedPin { return }
        guard let index = entries.firstIndex(where: { $0.videoId == videoID }) else { return }
        // Background/playback reports queued before completion cannot reopen it.
        if expectedPin != nil, entries[index].isComplete, !isComplete { return }
        let clamped = Self.clamped(progress, complete: isComplete)
        guard entries[index].progress != clamped || entries[index].isComplete != isComplete else { return }
        // Re-measure disk usage on completion and every 5 %, not per segment.
        let old = entries[index].progress
        let remeasure = isComplete || !old.isFinite || Int(clamped * 20) != Int(min(max(old, 0), 1) * 20)
        let pinnedAt = entries[index].pinnedAt
        entries[index].progress = clamped
        entries[index].isComplete = isComplete
        if remeasure {
            let bytes = await cache.pinnedBytes(videoID)
            if let i = entries.firstIndex(where: { $0.videoId == videoID && $0.pinnedAt == pinnedAt }) { entries[i].bytes = bytes }
        }
        save()
    }

    private static func clamped(_ progress: Double, complete: Bool) -> Double {
        complete ? 1 : (progress.isFinite ? min(max(progress, 0), 0.99) : 0)
    }

    public var totalBytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }

    private func save() {
        try? writeManifest(entries)
    }

    func replace(_ updated: [PinnedStream]) {
        entries = updated
        save()
    }

    func writeManifest(_ entries: [PinnedStream]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
    }
}
