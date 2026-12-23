import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Player")

// MARK: - Установка найденного источника

/// Единственное место, где источник YouTube попадает в плеер: и при первом
/// запуске, и после отказа. Откуда он взялся, решает `SourceResolver`.
extension PlaybackViewModel {
    /// Показывает в интерфейсе то, что умеет источник: качества и описание.
    func adoptSource(_ source: ResolvedStream, session: PlaybackSession) {
        playingSource = source
        playerInfo = source.info
        selectedFormat = nil
        let formats = QualityLimits.choices(source.info.formats)
        switch source.kind {
        case .hls:
            availableFormats = formats
            // Ответ плеера обещает больше качеств, чем есть в манифесте.
            session.run { [weak self] in
                let heights = try await session.wait { await self?.heightsOffered(by: source.url) ?? [] }
                guard let self, playingSource?.key == source.key, !heights.isEmpty else { return }
                availableFormats.removeAll { !heights.contains($0.height) }
                if let selectedFormat, !heights.contains(selectedFormat.height) { self.selectedFormat = nil }
            }
        case .files:
            availableFormats = formats.filter { source.offeredHeights.contains($0.height) }
        case .muxed:
            availableFormats = formats.filter { $0.url == source.url }
        }
        log.notice("[source] \(source.key) formats=\(availableFormats.count) url=\(PlaybackURLDiagnostics.safeSummary(source.url))")
    }

    /// `false`: источник некому отдать (файлам нужен прокси).
    func installSource(_ source: ResolvedStream, video: Video, session: PlaybackSession) async throws -> Bool {
        let maxHeight = settings.preferredQuality.maxHeight
        if let maxHeight { selectedFormat = availableFormats.first { $0.height <= maxHeight } }
        startup.address = source.url
        let audioOnly = wantsAudioOnly(video)
        guard let url = try await streamCachePlaybackURL(
            for: video, source: source, maxHeight: maxHeight, audioOnly: audioOnly, session: session
        ) else { return false }

        let item = AVPlayerItem(asset: AVURLAsset(
            url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": source.headers]
        ))
        item.audioTimePitchAlgorithm = .spectral
        // Быстрый старт: полсекунды данных и 360p, качество поднимается после готовности.
        item.preferredForwardBufferDuration = 0.5
        if source.kind != .muxed { item.limitQuality(to: 360) }
        noteConfiguredProxy(url, audioOnly: audioOnly)
        isQualityChangePending = false
        engine.install(item)
        duration = source.info.video.duration ?? 0
        // Приёмнику нельзя начинать с нуля, если есть сохранённое место.
        let startsWhenReady = usesAirPlayRoute && !video.isLive && (savedPositionToRestore ?? 0) > 2
        observeSourceReadiness(item, source: source, video: video, session: session, startsWhenReady: startsWhenReady)
        observeItemLifecycle(item)
        setupRemoteCommandCenter()
        if !startsWhenReady { requestPlaybackStart(expectedItem: item, reason: "network playback") }
        updateNowPlayingInfo()
        // Безусловный вызов продлил бы показ кнопок, открытых касанием.
        if controlsVisible { scheduleControlsHide() }
        return true
    }

    private func observeSourceReadiness(_ item: AVPlayerItem, source: ResolvedStream, video: Video,
                                        session: PlaybackSession, startsWhenReady: Bool) {
        itemObserverTask?.cancel()
        itemObserverTask = session.run { [weak self] in
            let status = try await session.wait { await Self.waitForPlaybackItemStatus(item, timeout: .seconds(20)) }
            guard let self, player.currentItem === item else { return }
            guard status == .readyToPlay else {
                log.error("[source] \(source.key) не открылся: \(String(describing: (item.error as NSError?)?.code))")
                // Сторож воспроизведения мог заметить отказ раньше.
                if sourceSearchTask == nil { startSourceSearch(video: video, error: item.error) }
                return
            }
            startup.source = source.key.description
            if startup.ready == nil {
                startup.ready = startup.elapsed
                log.notice("[source] \(source.key) готов через \(startup.elapsed), заготовлено: \(startup.prepared)")
            }
            restoreWatchPositionIfNeeded()
            if startsWhenReady { requestPlaybackStart(expectedItem: item, reason: "receiver restore ready") }
            loadAudioTracks(from: item)
            engine.finishPreparing()
            applyAudioOnlyDecision()
            try await raiseQuality(of: item, source: source, session: session)
        }
    }

    /// Подсказка меняется на том же элементе, поэтому картинка не прерывается.
    private func raiseQuality(of item: AVPlayerItem, source: ResolvedStream, session: PlaybackSession) async throws {
        try await session.sleep(.milliseconds(800))
        guard player.currentItem === item else { return }
        if startup.fullQuality == nil { startup.fullQuality = startup.elapsed }
        // Большой запас вперёд: слабая сеть играет из буфера.
        item.preferredForwardBufferDuration = PlaybackBufferPolicy.videoForwardBuffer
        if source.kind != .muxed { item.limitQuality(to: settings.preferredQuality.maxHeight) }
    }
}
