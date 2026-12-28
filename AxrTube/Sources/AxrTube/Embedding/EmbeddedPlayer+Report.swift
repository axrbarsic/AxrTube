#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore

extension EmbeddedPlayer {
    /// Столько без единого нового байта при живой сети — поток умер, экран возьмёт новый адрес.
    private static let patience: TimeInterval = 40

    func observePlayer() {
        observations = [
            player.observe(\.timeControlStatus) { [weak self] _, _ in Task { @MainActor in self?.transportChanged() } },
            player.observe(\.isExternalPlaybackActive) { [weak self] _, _ in Task { @MainActor in self?.receiverChanged(); self?.report() } },
        ]
        progress = Task { [weak self] in
            for await fresh in await HLSCachingProxy.shared.progressUpdates() {
                guard let self else { return }
                cached = fresh
            }
        }
        for (name, act) in [
            (AVPlayerItem.didPlayToEndTimeNotification, { @MainActor (me: EmbeddedPlayer) in me.ended() }),
            (AVPlayerItem.playbackStalledNotification, { @MainActor (me: EmbeddedPlayer) in me.stalled() }),
        ] {
            Task { [weak self] in
                for await item in NotificationCenter.default.notifications(named: name).map({ ($0.object as AnyObject?).map(ObjectIdentifier.init) }) {
                    guard let self else { return }
                    if item == player.currentItem.map(ObjectIdentifier.init) { act(self) }
                }
            }
        }
    }

    private func ended() {
        isEnded = true
        engine.pause()
        refreshLockScreen()
        report()
    }

    private func stalled() {
        guard !isEnded else { return }
        isStalled = true
        engine.noteAdvancing()
        report()
    }

    /// Плеер мог остановиться или пойти сам: например, кнопкой в окошке поверх других приложений.
    private func transportChanged() {
        if opening == nil {
            switch player.timeControlStatus {
            case .playing: isStalled = false; engine.noteAdvancing()
            case .paused where !isStalled: engine.noteStopped()
            default: break
            }
        }
        refreshLockScreen()
        report()
    }

    func startClock() {
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, source != nil else { break }
                watch()
                report()
            }
            self?.clock = nil
        }
    }

    /// Вернулись данные — играем дальше; элемент сломался или молчит слишком долго — говорим экрану.
    private func watch() {
        guard problem == nil, opening == nil, let item = player.currentItem else { return }
        if item.status == .failed {
            let reason = item.error ?? URLError(.unknown)
            if !revive(after: reason, at: time, plays: route.allowsPlayback) { fail(reason) }
            return
        }
        if isStalled, player.timeControlStatus == .paused, item.isPlaybackLikelyToKeepUp { route.startAudible(reason: "stall") }
        let waits = isStalled || player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        guard waits, NetworkPathObserver.shared.isAvailable else { return waitingSince = nil }
        // На слабой сети данные идут медленно, но идут: повторное открытие выбросило бы недокачанный кусок.
        let end = PlaybackViewModel.bufferedEnd(of: item, at: time)
        if abs(end - loadedEnd) > 0.05 { (loadedEnd, waitingSince) = (end, nil) }
        let since = waitingSince ?? Date()
        waitingSince = since
        if Date().timeIntervalSince(since) > Self.patience { fail(URLError(.timedOut)) }
    }

    // MARK: - Экран блокировки

    func publishLockScreen() {
        guard let source else { return }
        nowPlaying.publish(NowPlayingSnapshot(
            videoID: source.id, title: source.title, channel: source.channel, isAudio: !hasPicture, isLive: !source.keeps && source.isHLS,
            elapsed: time, rate: Double(player.rate), duration: duration, artworkURL: source.artwork, hasNext: true, hasPrevious: true
        ))
    }

    func refreshLockScreen() {
        guard source != nil else { return }
        if !nowPlaying.refresh(elapsed: time, rate: Double(player.rate)) { publishLockScreen() }
    }

    // MARK: - Сведения для экранов

    private var hasPicture: Bool { (player.currentItem?.presentationSize.width ?? 0) > 0 }

    /// Повторять прежнее незачем: экраны перестраиваются от каждого сообщения.
    func report() {
        survive()
        let fresh = snapshot()
        guard lastReport?.isEqual(to: fresh) != true else { return }
        lastReport = fresh as NSDictionary
        onReport?(fresh)
    }

    public func repeatReport() {
        lastReport = nil
        report()
    }

    private func snapshot() -> [String: Any] {
        let item = player.currentItem, size = item?.presentationSize ?? .zero, now = time
        var news: [String: Any] = [
            "playing": player.timeControlStatus == .playing && opening == nil,
            "loading": problem == nil && (opening != nil || isStalled || player.timeControlStatus == .waitingToPlayAtSpecifiedRate),
            "ended": isEnded, "texture": 1, "width": Int(size.width), "height": Int(size.height),
            "position": milliseconds(now), "buffered": milliseconds(bufferedEnd(from: now)),
            "kept": (cached?.ranges ?? []).flatMap { [$0.lowerBound, $0.upperBound] }, "whole": cached?.isComplete == true,
            "traffic": TrafficMeter.shared.snapshot.video, "stats": stats(size),
            "pictures": heights.map { ["height": $0, "label": $0] },
            "sounds": tracks.tracks.count < 2 ? [] : tracks.tracks.map {
                ["language": $0.languageCode, "name": $0.name, "original": $0.isOriginal, "selected": $0 == tracks.selected]
            },
        ]
        news["video"] = source?.id
        // Картинка ушла на телевизор: на телефоне её и не должно быть.
        news["shown"] = player.isExternalPlaybackActive ? nil : screen.isShown
        news["tv"] = receiverNews
        news["error"] = problem
        if duration > 0 { news["duration"] = milliseconds(duration) }
        return news
    }

    private func milliseconds(_ time: TimeInterval) -> Int { Int((time * 1000).rounded()) }

    private func bufferedEnd(from now: TimeInterval) -> TimeInterval {
        let loaded = (player.currentItem?.loadedTimeRanges ?? []).map(\.timeRangeValue).compactMap { range -> ClosedRange<Double>? in
            let start = range.start.seconds, end = range.end.seconds
            return start.isFinite && end.isFinite && end > start ? start...end : nil
        }
        return ContiguousPlaybackBuffer.end(at: now, ranges: loaded + (cached?.ranges ?? []))
    }

    private func stats(_ size: CGSize) -> [String: Any] {
        let events = player.currentItem?.accessLog()?.events ?? []
        func whole(_ rate: Double?) -> Int { rate.flatMap { $0.isFinite && $0 > 0 ? Int($0) : nil } ?? 0 }
        return [
            "width": Int(size.width), "height": Int(size.height), "codec": source?.directSound?.key ?? (size.width > 0 ? "avc1" : "mp4a"),
            "bitrate": whole(events.last?.indicatedBitrate), "network": whole(events.last?.observedBitrate),
            "dropped": events.reduce(0) { $0 + max(0, $1.numberOfDroppedVideoFrames) },
            "stalls": events.reduce(0) { $0 + max(0, $1.numberOfStalls) },
        ]
    }
}
#endif
