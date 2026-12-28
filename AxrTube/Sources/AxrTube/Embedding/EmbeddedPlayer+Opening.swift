#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Player")

extension EmbeddedPlayer {
    /// Собирает источник, дожидается готовности и пускает с нужного места.
    func load(_ source: EmbeddedSource, at place: TimeInterval, plays: Bool) {
        let session = engine.beginSession(), old = (player.currentItem?.asset as? AVURLAsset)?.url
        engine.pause()
        engine.install(nil)
        engine.prepare()
        (opening, opensPlaying, isStalled, waitingSince) = (place, plays, false, nil)
        // Видео с кэша отдаёт сам телефон, приёмнику его не достать: без прямого потока уходит один звук.
        let isForReceiver = receiver.needsDirect && suitsReceiver(source)
        if player.allowsExternalPlayback != isForReceiver { player.allowsExternalPlayback = isForReceiver }
        publishLockScreen()
        session.run { [weak self] in
            guard let self else { return }
            do {
                if let old { await HLSCachingProxy.shared.endSession(matching: old) }
                let item = try await makeItem(source, at: place, session: session)
                engine.install(item)
                let status = try await session.wait { await PlaybackViewModel.waitForPlaybackItemStatus(item, timeout: .seconds(40)) }
                guard status == .readyToPlay else {
                    throw item.error ?? URLError(.timedOut)
                }
                try await arrive(item, session: session, plays: plays)
            } catch is CancellationError {
                return
            } catch {
                if !revive(after: error, at: opening ?? place, plays: plays) { fail(error) }
            }
        }
        startClock()
        tellEffects()
        report()
    }

    private func makeItem(_ source: EmbeddedSource, at place: TimeInterval, session: PlaybackSession) async throws -> AVPlayerItem {
        let height = maxHeight
        let isDirect = receiver.needsDirect && suitsReceiver(source)
        let local = isDirect ? nil : try await session.waitForProxy { await source.proxied(maxHeight: height, startAt: place) }
        // Без сети прямой адрес не поможет.
        if local == nil, source.isOffline { throw URLError(.notConnectedToInternet) }
        let item: AVPlayerItem = if let local { AVPlayerItem(url: local) } else { try await session.wait { try await source.directItem() } }
        item.audioTimePitchAlgorithm = .spectral
        item.preferredForwardBufferDuration = source.directSound != nil ? 30 : PlaybackBufferPolicy.videoForwardBuffer
        if source.isHLS { item.limitQuality(to: height) }
        return item
    }

    /// Элемент готов: перейти на место, выбрать язык и только потом дать звук.
    private func arrive(_ item: AVPlayerItem, session: PlaybackSession, plays: Bool) async throws {
        #if os(iOS)
        await listen(to: item)
        #endif
        try session.check()
        // Конец настоящий, а не из заголовка файла: иначе после ролика шла бы тишина.
        if item.duration.seconds > duration + 2 { item.forwardPlaybackEndTime = CMTime(seconds: duration, preferredTimescale: 600) }
        let place = opening ?? 0
        if place > 0 {
            let target = CMTime(seconds: place, preferredTimescale: 600)
            _ = try await session.wait { await self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) }
        }
        opening = nil
        tracks.read(from: item, wanted: language)
        engine.finishPreparing()
        if plays { route.userPlay(reason: "source ready") }
        publishLockScreen()
        report()
        if let source, source.isHLS, receiver.stage == nil { screen.watch(source.id) }
        if let source, source.isHLS, source.keeps { heights = try await session.wait { await Self.heights(of: source) } }
    }

    func fail(_ error: any Error) {
        let reason = error as NSError
        log.error("[embedded] \(source?.id ?? ""): \(reason.domain) \(reason.code)")
        problem = "\(reason.localizedDescription) (\(reason.code))"
        opening = nil
        engine.fail(error)
        refreshLockScreen()
        report()
    }

    /// Качества из плейлиста, который прокси только что положил на диск.
    private static func heights(of source: EmbeddedSource) async -> [Int] {
        guard let data = await StreamSegmentCache.shared.named(video: source.id, name: "master") else { return [] }
        let all = HLSPlaylistText.variants(in: String(decoding: data, as: UTF8.self), base: source.url).map(\.height)
        return Set(all.filter { $0 > 0 }).sorted(by: >)
    }

    /// Живой звук для осциллографов: из потока iOS его не отдаёт, поэтому волна берётся из скачанных кусков.
    private func listen(to item: AVPlayerItem) async {
        guard let id = source?.id else { return }
        scope = nil
        if (item.asset as? AVURLAsset)?.url.host == "127.0.0.1" {
            let fresh = StreamAudioScope(videoID: id, player: player)
            fresh.start()
            scope = fresh
            RealtimeAudioScopeRegistry.shared.activate(fresh)
        } else if receiver.stage == nil, let heard = try? await RealtimeAudioScopeCapture.makeAttachment(on: item, videoID: id), player.currentItem === item {
            item.audioMix = heard.mix
            RealtimeAudioScopeRegistry.shared.activate(heard.context)
        }
    }
}
#endif
