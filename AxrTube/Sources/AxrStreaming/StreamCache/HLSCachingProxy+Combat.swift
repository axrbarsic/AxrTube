import Foundation

/// Одна заранее выбранная аудиодорожка: прокси не выбирает голос сам.
public struct CombatAudioTrack: Codable, Equatable, Sendable {
    package static let fileName = "combat-audio"
    /// Дорожка, которую попросили скачать целиком. Прослушивание её не меняет.
    package static let pinnedFileName = "pin-track"
    public var url: URL
    public var key: String
    /// Язык, который пользователь выбрал явно на момент сохранения.
    public var preferredLanguage: String?

    public init(url: URL, key: String, preferredLanguage: String? = nil) {
        self.url = url
        self.key = key
        self.preferredLanguage = preferredLanguage
    }
}

/// Ограничение запаса вперёд. Запас растёт вместе с прослушанным: брошенный
/// ролик стоит ~0,4 МБ, а длинное прослушивание переживает обрыв на 5 минут.
struct CombatPrefetchWindow: Equatable, Sendable {
    package static let initial = 60.0
    package static let maximum = 300.0
    private(set) var listened = 0.0
    package private(set) var lastIndex: Int?
    /// Ролик попросили сохранить: запас не ограничен.
    package var isUnlimited = false
    /// Докачка пачками: радиомодуль отдыхает, пока запас не упадёт вдвое.
    package private(set) var filling = true

    package var seconds: Double { isUnlimited ? .infinity : min(Self.maximum, Self.initial + listened) }

    mutating func served(_ index: Int, duration: Double, skipped: Set<Int> = []) {
        defer { lastIndex = index }
        guard let last = lastIndex, index != last else { return }
        // Перескок через вставку — то же прослушивание подряд, а не перемотка.
        if index > last, (last + 1..<index).allSatisfy(skipped.contains) { listened += duration } else { listened = 0; filling = true }
    }

    package mutating func next(cursor: Int, starts: [Double], done: Set<Int>, unavailable: Set<Int>) -> Int? {
        guard starts.indices.contains(cursor) else { return nil }
        let origin = starts[cursor]
        let missing = (cursor..<starts.count).first { !done.contains($0) }
        guard let missing else { filling = false; return nil }
        let ahead = starts[missing] - origin
        if ahead >= seconds { filling = false } else if ahead < seconds / 2 { filling = true }
        guard filling else { return nil }
        return (missing..<starts.count).first {
            starts[$0] - origin < seconds && !done.contains($0) && !unavailable.contains($0)
        }
    }
}

extension HLSCachingProxy {
    /// Сколько держать запрос сегмента, пока сеть пропала, прежде чем ответить ошибкой.
    static let combatHold: TimeInterval = 20

    func combatMaster(session id: String, track: CombatAudioTrack) async -> LoopbackHTTPServer.Response {
        if let video = session?.video, let data = try? JSONEncoder().encode(track) {
            await cache.storeNamed(data, video: video, name: CombatAudioTrack.fileName)
        }
        guard session?.id == id else { return .init(status: 404) }
        let pid = registerPlaylist(track.url, isAudio: true, key: track.key)
        session?.expectedAudioRendition = track.key
        let codec = track.key.hasPrefix("itag233") || track.key.hasPrefix("file139") ? "mp4a.40.5" : "mp4a.40.2"
        let text = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=160000,CODECS=\"\(codec)\"\n/\(id)/pl/\(pid).m3u8\n"
        return .init(status: 200, contentType: Self.playlistMime, body: Data(text.utf8))
    }

    /// Дорожка, целиком лежащая на диске; с ней сеть не нужна совсем.
    public func savedCombatTrack(video: String, preferredLanguage: String?, requireComplete: Bool = true,
                                 skipping parts: SkippedParts = .none) async -> CombatAudioTrack? {
        for name in [CombatAudioTrack.fileName, CombatAudioTrack.pinnedFileName] {
            guard let data = await cache.named(video: video, name: name),
                  let track = try? JSONDecoder().decode(CombatAudioTrack.self, from: data),
                  track.preferredLanguage == preferredLanguage else { continue }
            if await isSaved(track, video: video, requireComplete: requireComplete, skipping: parts) { return track }
        }
        return nil
    }

    /// Дорожка, скачанная заранее по просьбе пользователя.
    public func pinnedCombatTrack(video: String, requireComplete: Bool) async -> CombatAudioTrack? {
        guard let data = await cache.named(video: video, name: CombatAudioTrack.pinnedFileName),
              let track = try? JSONDecoder().decode(CombatAudioTrack.self, from: data),
              await isSaved(track, video: video, requireComplete: requireComplete, skipping: .none) else { return nil }
        return track
    }

    /// Скачать до конца то, что играет: ролик попросили сохранить.
    func keepWholeTrack(_ video: String) {
        guard session?.video == video, session?.direct != nil else { return }
        session?.window.isUnlimited = true
    }

    /// Играющий ролик ещё набирает запас, и вся сеть нужна ему.
    var isFillingAhead: Bool {
        guard let session, session.direct != nil, !workers.isEmpty else { return false }
        return session.window.filling && !session.window.isUnlimited
    }

    private func isSaved(_ track: CombatAudioTrack, video: String, requireComplete: Bool,
                         skipping parts: SkippedParts) async -> Bool {
        guard let stored = await cache.named(video: video, name: "pl-" + track.key) else { return false }
        let info = HLSPlaylistText.mediaPlaylist(String(decoding: stored, as: UTF8.self), base: track.url)
        guard info.isComplete else { return false }
        for resource in info.resources {
            guard await cache.hasNamed(video: video, name: HLSPlaylistText.resourceName(resource, rendition: track.key)) else { return false }
        }
        let done = await cache.cachedIndices(video: video, rendition: track.key)
        var starts: [Double] = [], time = 0.0
        for duration in info.segmentDurations { starts.append(time); time += duration }
        let ready = done.union(parts.indices(starts: starts, durations: info.segmentDurations))
        return requireComplete ? info.segments.indices.allSatisfy(ready.contains) : !done.isEmpty
    }

    /// Старые сохранения «только звук» могли содержать автоматический дубляж:
    /// голос тогда не записывался. При наличии сети такой копии не доверяем.
    public func pinnedAudioIsOriginal(video: String) async -> Bool {
        guard await cache.named(video: video, name: PinnedStreamLibrary.audioOnlyMarker) == Data("1".utf8),
              let data = await cache.named(video: video, name: "master") else { return true }
        let voices = HLSAudioVoice.entries(in: String(decoding: data, as: UTF8.self), base: URL(fileURLWithPath: "/"))
        guard voices.contains(where: \.isDubbed) else { return true }
        for voice in voices where !voice.isDubbed {
            let plain = HLSPlaylistText.renditionKey(for: voice.url)
            if await cache.hasNamed(video: video, name: "pl-" + plain) { return false }
        }
        return true
    }

    /// Удерживает запрос плеера во время короткого обрыва вместо ошибки,
    /// после которой AVPlayer объявил бы весь ролик сломанным.
    func heldSegment(session id: String, playlist pid: Int, index: Int) async -> (Data, String)? {
        let deadline = Date().addingTimeInterval(Self.combatHold)
        while session?.id == id, !Task.isCancelled {
            if let result = await loadSegment(session: id, playlist: pid, index: index) { return result }
            guard session?.cacheOnly == false, Date() < deadline else { return nil }
            await refreshTask?.value
            try? await Task.sleep(for: .seconds(1))
        }
        return nil
    }

    /// Подписанные адреса живут около 6 часов и привязаны к сети. Новый
    /// плейлист подменяет адреса на ходу, не прерывая звук.
    func originRejected(session id: String, playlist pid: Int) {
        guard let s = session, s.id == id, s.direct != nil, let refresh = s.refresh, refreshTask == nil,
              Date().timeIntervalSince(s.refreshedAt) > 30 else { return }
        session?.refreshedAt = Date()
        refreshTask = Task { [weak self] in
            let url = await refresh()
            await self?.installRefreshed(url, session: id, playlist: pid)
        }
    }

    private func installRefreshed(_ url: URL?, session id: String, playlist pid: Int) async {
        defer { refreshTask = nil }
        guard let url, let s = session, s.id == id, let track = s.direct,
              let data = try? await fetchPlaylist(url, headers: s.headers) else { return }
        let info = HLSPlaylistText.mediaPlaylist(String(decoding: data, as: UTF8.self), base: url)
        guard session?.id == id, info.isComplete,
              info.segments.count == session?.playlists[pid]?.segments.count else { return }
        session?.playlists[pid]?.segments = info.segments
        session?.playlists[pid]?.origin = url
        session?.direct?.url = url
        session?.retryAt = [:]
        session?.attempts = [:]
        await cache.storeNamed(data, video: s.video, name: "pl-" + track.key)
        await cache.storeNamed(Data(url.absoluteString.utf8), video: s.video, name: "plurl-" + track.key)
        log.notice("[stream-cache] signed audio URLs refreshed")
    }
}
