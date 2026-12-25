import Foundation

// MARK: - Request routing
//
//   /<session>/master.m3u8        single-variant master
//   /<session>/pl/<id>.m3u8       media playlist (video or audio rendition)
//   /<session>/seg/<id>/<n>       segment n of playlist id
//   /<session>/x/<id>             other resource (init map, key)
extension HLSCachingProxy {
    static let playlistMime = "application/vnd.apple.mpegurl"

    package func handle(_ request: LoopbackHTTPServer.Request) async -> LoopbackHTTPServer.Response {
        let parts = request.path.split(separator: "?").first.map { $0.split(separator: "/").map(String.init) } ?? []
        guard parts.count >= 2, let s = session, parts[0] == s.id else { return .init(status: 404) }
        switch parts[1] {
        case "master.m3u8":
            return await master(session: s.id)
        case "live.m3u8":
            return await livePlaylist(session: s.id)
        case "pl" where parts.count == 3:
            guard let pid = Int(parts[2].replacingOccurrences(of: ".m3u8", with: "")) else { break }
            return await mediaPlaylist(session: s.id, playlist: pid)
        case "seg" where parts.count == 4:
            guard let pid = Int(parts[2]), let index = Int(parts[3]) else { break }
            session?.playlists[pid]?.cursor = index
            session?.playlists[pid]?.touched = Date()
            if s.direct != nil, let pl = s.playlists[pid], pl.durations.indices.contains(index) {
                let skipped = skippedIndices(pl)
                session?.window.served(index, duration: pl.durations[index], skipped: skipped)
            }
            let loaded = s.direct != nil
                ? await heldSegment(session: s.id, playlist: pid, index: index)
                : await loadSegment(session: s.id, playlist: pid, index: index)
            guard let (data, mime) = loaded else {
                return .init(status: 502)
            }
            return .init(status: 200, contentType: mime, body: data)
        case "x" where parts.count == 3:
            guard let oid = Int(parts[2]) else { break }
            return await other(session: s.id, id: oid)
        default:
            break
        }
        return .init(status: 404)
    }

    // MARK: Master

    private func master(session id: String) async -> LoopbackHTTPServer.Response {
        guard let s = session, s.id == id else { return .init(status: 404) }
        if let track = s.direct { return await combatMaster(session: id, track: track) }
        // У ролика из прямых файлов мастера в сети нет: по адресу лежит весь звук.
        let hasNoMaster = !s.usesFiles && DirectFileHLS.isFile(s.master)
        let online = s.cacheOnly || hasNoMaster ? nil : s.usesFiles ? s.fileMaster.map { (Data($0.utf8), Self.playlistMime) }
            : try? await fetch(s.master, .streamAddress, headers: s.headers)
        let text: String
        let fetchedValidMaster: Bool
        if let (data, _) = online, let fresh = String(data: data, encoding: .utf8), HLSPlaylistText.isMaster(fresh) {
            guard session?.id == id else { return .init(status: 404) }
            text = fresh
            fetchedValidMaster = true
            if let source = try? JSONEncoder().encode(StreamSource(master: s.master, headers: s.headers)) {
                await cache.storeNamed(source, video: s.video, name: StreamSource.fileName)
            }
            guard session?.id == id else { return .init(status: 404) }
            await cache.storeNamed(data, video: s.video, name: "master")
        } else if let data = await cache.named(video: s.video, name: "master"),
                  let stored = String(data: data, encoding: .utf8) {
            text = stored
            fetchedValidMaster = false
            log.notice("[stream-cache] master served from disk (offline)")
        } else {
            return .init(status: 502)
        }
        guard session?.id == id else { return .init(status: 404) }
        let storedSource = await cache.named(video: s.video, name: StreamSource.fileName)
            .flatMap { try? JSONDecoder().decode(StreamSource.self, from: $0) }
        guard session?.id == id else { return .init(status: 404) }
        let base = fetchedValidMaster ? s.master : (storedSource?.master ?? s.master)
        let all = HLSPlaylistText.variants(in: text, base: base)
        let budget = estimate.variantBudget(parallelConnections: StreamCachePolicy.prefetchConnections)
        // Offline: stay on the variant downloaded last time.
        let previous = await cache.named(video: s.video, name: "variant").flatMap { String(data: $0, encoding: .utf8) }
        // Offline, or a saved video: stay on the variant already downloaded.
        let pinned = await cache.isPinned(s.video)
        // Also reuse a variant that already has segments (e.g. an up-next head).
        let previousCached: Bool
        if let previous { previousCached = !(await cache.cachedIndices(video: s.video, rendition: previous).isEmpty) }
        else { previousCached = false }
        let reused = (!fetchedValidMaster || pinned || previousCached)
            ? all.first { HLSPlaylistText.renditionKey(for: $0.uri) == previous } : nil
        // Data saver on a stream without separate audio: take the lightest variant.
        let lightest = s.audioOnly && all.allSatisfy({ Self.audioRendition(in: text, base: base, group: $0.audioGroup) == nil })
            ? all.min(by: { $0.bandwidth < $1.bandwidth }) : nil
        guard session?.id == id else { return .init(status: 404) }
        guard let chosen = reused ?? lightest ?? HLSPlaylistText.selectVariant(all, maxHeight: s.maxHeight, bandwidthBudget: budget) else {
            return .init(status: 502)
        }
        let chosenKey = HLSPlaylistText.renditionKey(for: chosen.uri)
        await cache.storeNamed(Data(chosenKey.utf8), video: s.video, name: "variant")
        guard session?.id == id else { return .init(status: 404) }
        let selectedAudio = Self.audioRendition(in: text, base: base, group: chosen.audioGroup)
        let audioKeys = await cache.audioKeys(video: s.video, master: text, base: base)
        guard session?.id == id else { return .init(status: 404) }
        if fetchedValidMaster, s.fileMaster != nil, !s.usesFiles {
            let needed = [selectedAudio, s.audioOnly && selectedAudio != nil ? nil : chosen.uri].compactMap { $0 }
            if await playlistsAreRejected(needed, session: id, headers: s.headers) {
                guard session?.id == id else { return .init(status: 404) }
                log.notice("[stream-cache] HLS renditions rejected — using direct files")
                session?.usesFiles = true
                session?.prepared = [:]
                return await master(session: id)
            }
            guard session?.id == id else { return .init(status: 404) }
        }
        session?.expectedAudioRendition = selectedAudio.map { audioKeys[$0] ?? HLSPlaylistText.renditionKey(for: $0) }
        if s.audioOnly, let audioURL = selectedAudio {
            // Data saver: a master whose only variant is the audio rendition.
            let pid = registerPlaylist(audioURL, isAudio: true, key: audioKeys[audioURL])
            log.notice("[stream-cache] audio-only master (data saver)")
            let master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=160000,CODECS=\"mp4a.40.2\"\n/\(id)/pl/\(pid).m3u8\n"
            return .init(status: 200, contentType: Self.playlistMime, body: Data(master.utf8))
        }
        log.notice("[stream-cache] variant \(chosen.height)p bw=\(chosen.bandwidth) of \(all.count)")
        let rewritten = HLSPlaylistText.rewriteMaster(text, base: base, keep: chosen) { url in
            "/\(id)/pl/\(self.registerPlaylist(url, isAudio: url != chosen.uri, key: audioKeys[url])).m3u8"
        }
        return .init(status: 200, contentType: Self.playlistMime, body: Data(rewritten.utf8))
    }

    func registerPlaylist(_ url: URL, isAudio: Bool, key: String? = nil) -> Int {
        let rendition = key ?? HLSPlaylistText.renditionKey(for: url)
        if let existing = session?.playlists.first(where: { $0.value.rendition == rendition })?.key {
            session?.playlists[existing]?.origin = url
            return existing
        }
        let pid = (session?.playlists.keys.max() ?? 0) + 1
        session?.playlists[pid] = Playlist(origin: url, rendition: rendition, isAudio: isAudio)
        return pid
    }

    // MARK: Media playlists

    private func mediaPlaylist(session id: String, playlist pid: Int) async -> LoopbackHTTPServer.Response {
        guard let s = session, s.id == id, let pl = s.playlists[pid] else { return .init(status: 404) }
        let name = "pl-" + pl.rendition
        let text: String
        let base: URL
        let ready = session?.prepared.removeValue(forKey: pl.origin)
        var fetched = ready
        // Дорожка целиком на диске: у сети спрашивать нечего, а на слабой связи пришлось бы ждать.
        if fetched == nil, !s.cacheOnly, await !hasWholeRendition(pl.rendition, video: s.video) { fetched = try? await fetchPlaylist(pl.origin, headers: s.headers) }
        guard session?.id == id else { return .init(status: 404) }
        if let data = fetched,
           let fresh = String(data: data, encoding: .utf8), fresh.hasPrefix("#EXTM3U") {
            text = fresh
            base = pl.origin
        } else if let data = await cache.named(video: s.video, name: name),
                  let stored = String(data: data, encoding: .utf8) {
            text = stored
            base = await cache.named(video: s.video, name: "plurl-" + pl.rendition)
                .flatMap { String(data: $0, encoding: .utf8) }.flatMap(URL.init(string:)) ?? pl.origin
        } else {
            return .init(status: 502)
        }
        guard session?.id == id else { return .init(status: 404) }
        let info = HLSPlaylistText.mediaPlaylist(text, base: base)
        if info.isComplete {
            await cache.storeNamed(Data(text.utf8), video: s.video, name: name)
            guard session?.id == id else { return .init(status: 404) }
            await cache.storeNamed(Data(pl.rendition.utf8), video: s.video,
                                   name: pl.isAudio ? "rendition-audio" : "rendition-video")
            await cache.storeNamed(Data(base.absoluteString.utf8), video: s.video, name: "plurl-" + pl.rendition)
        }
        let done = info.isComplete ? await cache.cachedIndices(video: s.video, rendition: pl.rendition) : []
        let required = Set(info.resources.map { HLSPlaylistText.resourceName($0, rendition: pl.rendition) })
        let available = await availableResources(video: s.video, names: required)
        let mime = await cache.named(video: s.video, name: "mime-" + pl.rendition).flatMap { String(data: $0, encoding: .utf8) }
        guard session?.id == id else { return .init(status: 404) }
        var starts: [Double] = []
        var t = 0.0
        for d in info.segmentDurations { starts.append(t); t += d }
        session?.playlists[pid]?.segments = info.segments
        session?.playlists[pid]?.starts = starts
        session?.playlists[pid]?.durations = info.segmentDurations
        session?.playlists[pid]?.done = done
        session?.playlists[pid]?.resources = required
        session?.playlists[pid]?.savedResources = available
        session?.playlists[pid]?.isFinite = info.isComplete
        let startAt = s.direct != nil && info.isComplete && s.startAt > 1 && s.startAt < t - 1 ? s.startAt : 0
        if startAt > 0 {
            session?.playlists[pid]?.cursor = max(0, (starts.firstIndex { $0 > startAt } ?? starts.count) - 1)
        }
        if let mime { session?.playlists[pid]?.mime = mime }
        session?.playlists[pid]?.touched = info.isComplete ? Date() : .distantPast
        notifyProgress()
        var rewritten = HLSPlaylistText.rewriteMedia(
            text, base: base,
            segmentURI: { "/\(id)/seg/\(pid)/\($0)" },
            rewrite: { url in "/\(id)/x/\(self.registerOther(url, rendition: pl.rendition))" }
        )
        if startAt > 0, let line = rewritten.firstIndex(of: "\n") {
            rewritten.insert(contentsOf: "\n#EXT-X-START:TIME-OFFSET=\(startAt),PRECISE=YES", at: line)
        }
        log.notice("[stream-cache] playlist \(pl.rendition): \(info.segments.count) segments, \(done.count) on disk")
        return .init(status: 200, contentType: Self.playlistMime, body: Data(rewritten.utf8))
    }

    package func hasWholeRendition(_ rendition: String, video: String) async -> Bool {
        guard let stored = await cache.named(video: video, name: "pl-" + rendition) else { return false }
        let info = HLSPlaylistText.mediaPlaylist(String(decoding: stored, as: UTF8.self), base: URL(fileURLWithPath: "/"))
        guard info.isComplete, !info.segments.isEmpty else { return false }
        for resource in info.resources {
            guard await cache.hasNamed(video: video, name: HLSPlaylistText.resourceName(resource, rendition: rendition)) else { return false }
        }
        return await cache.cachedIndices(video: video, rendition: rendition).isSuperset(of: info.segments.indices)
    }

    private func registerOther(_ url: URL, rendition: String) -> Int {
        let oid = (session?.others.keys.max() ?? 0) + 1
        session?.others[oid] = (url, HLSPlaylistText.resourceName(url, rendition: rendition))
        return oid
    }

    private func other(session id: String, id oid: Int) async -> LoopbackHTTPServer.Response {
        guard let s = session, s.id == id, let entry = s.others[oid] else { return .init(status: 404) }
        if let data = await cache.named(video: s.video, name: entry.name), !data.isEmpty {
            guard session?.id == id else { return .init(status: 404) }
            resourceStored(entry.name)
            return .init(status: 200, body: data)
        }
        guard !s.cacheOnly, let (data, mime) = try? await fetch(entry.url, s.audioOnly ? .audio : .video, headers: s.headers) else { return .init(status: 502) }
        guard session?.id == id else { return .init(status: 404) }
        if await cache.storeNamed(data, video: s.video, name: entry.name), session?.id == id {
            resourceStored(entry.name)
        }
        return session?.id == id ? .init(status: 200, contentType: mime, body: data) : .init(status: 404)
    }

    private func resourceStored(_ name: String) {
        guard let playlists = session?.playlists else { return }
        for (id, info) in playlists where info.resources.contains(name) {
            session?.playlists[id]?.savedResources.insert(name)
        }
        notifyProgress()
    }
}
