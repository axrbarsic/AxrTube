import Foundation

// MARK: - Звук, который попросили скачать заранее
//
// Самая лёгкая дорожка целиком. Рассчитано на сеть, которая то есть, то нет:
// каждый кусок ложится на диск сразу, а обрыв не заставляет заново спрашивать адреса.
extension PinnedStreamCompleter {
    /// Дорожки ролика, лучшая первой. Ошибка сети бросается, чтобы повторить скоро.
    public typealias LightResolver = @Sendable (_ video: String, _ needsFiles: Bool) async throws -> [CombatAudioTrack]

    private static let connections = 4

    public func setLightResolver(_ resolver: @escaping LightResolver) { lightResolver = resolver }

    func isLight(_ video: String) async -> Bool {
        await cache.named(video: video, name: PinnedStreamLibrary.audioOnlyMarker)
            == Data(PinnedStreamLibrary.lightMarkerValue.utf8)
    }

    /// `.deferred` — помешала сеть, продолжим через пару секунд с того же места.
    func completeLight(_ video: String, pin: UUID, report: GuardedReport) async -> Outcome {
        guard await mayContinue(video, pin: pin) else { return .deferred }
        for attempt in 0..<2 {
            // Со второго раза адреса берутся заново: прежние устарели.
            var manifest = attempt == 0 ? await PinnedStreamManifest.read(video, cache: cache) : nil
            if manifest == nil {
                do { try await renewLightTrack(video, pin: pin) } catch {
                    if DownloadPace.isRefusal(error) { return .refused }
                    return DownloadPace.isLostNetwork(error) ? .deferred : .failed
                }
                manifest = await PinnedStreamManifest.read(video, cache: cache)
            }
            guard let manifest, let track = manifest.tracks.first else { return .failed }
            let result = await downloadLight(video, pin: pin, track: track, manifest: manifest, report: report)
            let (progress, complete) = await manifest.state(video, cache: cache)
            guard await cache.pinGeneration(video) == pin else { return .deferred }
            await report(video, pin, progress, complete)
            if complete { log.notice("[pinned] \(video) light audio complete"); return .complete }
            if result == .interrupted { return .deferred }
            if result == .throttled { return .refused }
        }
        return .failed
    }

    private func mayContinue(_ video: String, pin: UUID) async -> Bool {
        guard !Task.isCancelled, network().available, await cache.pinGeneration(video) == pin else { return false }
        // Новинки без просьбы качаются только там, где трафик ничего не стоит.
        if !hasFreeWiFi(), await isNews(video) { return false }
        return await proxy.activeVideoID != video
    }

    /// Новые адреса той же дорожки: номера кусков совпадают, скачанное остаётся в силе.
    private func renewLightTrack(_ video: String, pin: UUID) async throws {
        guard let lightResolver else { throw APIError.unavailable("Нет источника звука") }
        let wait = pace.addressTurn()
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        guard await mayContinue(video, pin: pin) else { throw URLError(.cancelled) }
        let known = await cache.named(video: video, name: CombatAudioTrack.pinnedFileName)
            .flatMap { try? JSONDecoder().decode(CombatAudioTrack.self, from: $0) }
        for needsFiles in [false, true] {
            let tracks = try await lightResolver(video, needsFiles)
            for track in tracks.filter({ $0.key == known?.key }) + tracks.filter({ $0.key != known?.key }) {
                let playlist: Data
                do { playlist = try await proxy.fetchPlaylist(track.url, headers: ResolvedStream.webHeaders) } catch {
                    if await proxy.isRejected(error) { continue }
                    throw error
                }
                let info = HLSPlaylistText.mediaPlaylist(String(decoding: playlist, as: UTF8.self), base: track.url)
                guard info.isComplete else { continue }
                guard await cache.storeNamed(playlist, video: video, name: "pl-" + track.key, expectedPin: pin),
                      await cache.storeNamed(try JSONEncoder().encode(track), video: video,
                                             name: CombatAudioTrack.pinnedFileName, expectedPin: pin) else {
                    throw APIError.unavailable("Не удалось записать на диск")
                }
                return
            }
        }
        throw APIError.unavailable("Отдельного звука у ролика нет")
    }

    private enum Progress { case finished, interrupted, refused, throttled }

    private func downloadLight(_ video: String, pin: UUID, track: PinnedStreamManifest.Track,
                               manifest: PinnedStreamManifest, report: GuardedReport) async -> Progress {
        let done = await cache.cachedIndices(video: video, rendition: track.key)
        // Новинка идёт строго через Wi-Fi, даже если остальное iPhone пустил по сотовой.
        let allowsMobile = await !isNews(video)
        var pieces: [(name: String?, index: Int, url: URL)] = []
        for url in track.resources {
            let name = HLSPlaylistText.resourceName(url, rendition: track.key)
            if await !cache.hasNamed(video: video, name: name) { pieces.append((name, 0, url)) }
        }
        for index in track.segments.indices where !done.contains(index) { pieces.append((nil, index, track.segments[index])) }

        return await withTaskGroup(of: Progress.self) { group in
            var rest = pieces.makeIterator()
            func add() {
                guard let piece = rest.next() else { return }
                group.addTask { [http, cache, proxy] in
                    // Сначала тот ролик, который слушают прямо сейчас.
                    while await proxy.isFillingAhead, await self.mayContinue(video, pin: pin) {
                        try? await Task.sleep(for: .seconds(1))
                    }
                    guard await self.mayContinue(video, pin: pin) else { return .interrupted }
                    let request = HLSCachingProxy.originRequest(piece.url, headers: manifest.source.headers, allowsMobileNetwork: allowsMobile)
                    guard let (data, response) = try? await http.data(for: request, .requestedAudio) else { return .interrupted }
                    if (response as? HTTPURLResponse)?.statusCode == 429 { return .throttled }
                    guard let code = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= code, !data.isEmpty else { return .refused }
                    await self.count(data)
                    let stored = if let name = piece.name {
                        await cache.storeNamed(data, video: video, name: name, expectedPin: pin)
                    } else {
                        await cache.storeSegment(data, video: video, rendition: track.key, index: piece.index, expectedPin: pin)
                    }
                    return stored ? .finished : .refused
                }
            }
            for _ in 0..<Self.connections { add() }
            // Чаще раза в секунду не сообщаем: каждая запись отвлекает экран.
            var reported = Date()
            for await result in group {
                guard result == .finished else { group.cancelAll(); return result }
                if Date().timeIntervalSince(reported) > 1 {
                    reported = Date()
                    await report(video, pin, await manifest.state(video, cache: cache).0, false)
                }
                add()
            }
            return .finished
        }
    }
}
