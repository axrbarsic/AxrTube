import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Player")

// MARK: - Открытие ролика

extension PlaybackViewModel {
    public func load(video: Video) { selectVideo(video, recordHistory: true) }

    /// `switchingAt`: тот же ролик переоткрывается в другом режиме с этого места.
    func selectVideo(_ video: Video, recordHistory: Bool, switchingAt position: TimeInterval? = nil) {
        // SwiftUI может попросить один ролик дважды подряд.
        if position == nil, isLoading, currentVideo?.hasSamePlaybackSource(as: video) == true { return }
        log.notice("[open] \(video.id), до него \(currentVideo?.id ?? "ничего")")
        promises.opened()
        let old = currentVideo
        if old?.id != video.id { TrafficMeter.shared.startVideo() }
        startup = StartupReport()
        invalidatePlaybackWork()
        modeResumePosition = position
        mobilePath.reset()
        if position == nil { route.interruption.selectedItem() }
        isQualityChangePending = false
        if reopenParked(video) { return }

        endStreamCacheSession()
        parkedVideoId = nil
        // Место в прежнем ролике отправляется до того, как его часы обнулятся.
        let leaveOld = tracker.begin(
            video.id, session: InnerTubeAPI.generateCPN(),
            leavingAt: settings.historyState == .enabled ? currentTime : nil, of: duration
        )
        Task { await leaveOld() }

        clearScreen()
        if let old, old.id != video.id {
            if recordHistory { history.append(old) }
            returnFromExternalVideoID = nil
        }
        hasPrevious = !history.isEmpty
        moveWatchedOwner(to: video.id)
        currentVideo = video
        rating.reset(for: video.id)
        _ = captionsManager.beginPlaybackItem(video.id, bookMetadata: TranscriptBookMetadata(
            videoID: video.id, title: video.title, channelTitle: video.channelTitle, duration: video.duration
        ))
        resetSources()

        engine.prepare()
        startLoading(video)
        if let place = video.queuePlace {
            hasNext = true
            prefetchQueue(from: place + 1)
        }
    }

    /// «Повторить» после ошибки: тот же ролик с места остановки.
    public func retryLoad() {
        guard let video = currentVideo else { return }
        log.notice("[open] \(video.id) заново по нажатию «Повторить»")
        if settings.policy.keepsSource, !video.isLive {
            let position = pendingSeekTarget ?? savedPositionToRestore ?? currentTime
            if position > 0 { modeResumePosition = position }
        }
        startup = StartupReport()
        invalidatePlaybackWork()
        route.interruption.selectedItem()
        parkedVideoId = nil
        quality.cancel()
        resetSources(keepingQuality: true)
        engine.prepare()
        session.run { [weak self] in
            // Прежний ответ YouTube, скорее всего, и был причиной отказа.
            await VideoPreloadCache.shared.forgetPlayer(video.id)
            self?.startLoading(video)
        }
    }

    private func startLoading(_ video: Video) {
        let session = session
        session.run { [weak self] in try await self?.open(video, session: session) }
    }

    /// Ролик после «Стоп» ещё стоит в плеере: играть можно сразу, без сети.
    private func reopenParked(_ video: Video) -> Bool {
        guard parkedVideoId == video.id, currentVideo?.hasSamePlaybackSource(as: video) == true,
              let item = player.currentItem, item.status == .readyToPlay else { return false }
        let fromStart = videoEnded
        parkedVideoId = nil
        videoEnded = false
        currentVideo = video
        engine.pause()
        engine.finishPreparing()
        observeItemLifecycle(item)
        applyAudioOnlyDecision()
        if fromStart { seek(to: 0) }
        requestPlaybackStart(expectedItem: item, reason: "same-video resume")
        updateNowPlayingInfo()
        return true
    }

    /// Кадр и подробности прежнего ролика не должны мелькнуть в новом.
    private func clearScreen() {
        engine.pause()
        engine.install(nil)
        route.cancelPendingWork()
        controlsTimer?.cancel()
        controlsVisible = false
        videoEnded = false
        (currentTime, duration) = (0, 0)
        playerInfo = nil
        (relatedVideos, chapters, endCards) = ([], [], [])
        hasNext = false
        captionsManager.reset()
        sound.reset()
        sponsors.reset()
        skippedParts = .none
    }

    private func resetSources(keepingQuality: Bool = false) {
        cancelPendingStreamRecovery()
        sourceAttempts = StreamAttempts()
        playingSource = nil
        if !keepingQuality { quality.reset() }
    }

    // MARK: - Выбор источника

    /// От дешёвого к дорогому: файл, сохранённый поток, боевой режим, сеть.
    func open(_ video: Video, session: PlaybackSession) async throws {
        try session.check()
        engine.prepare()
        applyAudioOnlyDecision()
        // Экран блокировки показывает название сразу, не дожидаясь сети.
        setupRemoteCommandCenter()
        #if canImport(UIKit)
        if route.allowsPlayback { _ = route.activateSession(reason: "load pre-seed") }
        #endif
        updateNowPlayingInfo()

        let remembered = try await session.wait {
            await VideoStateStore.shared.restoredPosition(for: video.id, actualDuration: video.duration ?? 0)
        }
        let position = modeResumePosition ?? remembered
        modeResumePosition = nil
        savedPositionToRestore = position > 0 ? position : nil

        let offline = !NetworkPathObserver.shared.isAvailable
        if video.localFileURL != nil || offline, openFile(video) { return }
        if try await prefersSavedStream(video, offline: offline, session: session),
           try await playSavedStreamIfAvailable(video, session: session) { return }
        guard settings.policy.allowsVideo else {
            try await loadCombatAudio(video, session: session)
            return
        }
        do { try await openOnline(video, session: session) } catch {
            try session.check()
            guard !(error is CancellationError) else { return }
            log.error("[open] \(video.id): \(error)")
            engine.finishPreparing()
            // Сеть подвела: сгодится и то, что успело сохраниться.
            if try await !playSavedStreamIfAvailable(video, session: session) { engine.fail(error) }
        }
    }

    /// Адрес файла берётся из библиотеки, а не из ролика: чужой адрес сюда не попадёт.
    private func openFile(_ video: Video) -> Bool {
        guard let saved = library.playable(video.id), let file = saved.localFileURL else { return false }
        currentVideo?.localFileURL = file
        currentVideo?.localMediaKind = saved.localMediaKind
        applyAudioOnlyDecision()
        playLocalItem(AVPlayerItem(url: file), video: currentVideo ?? saved, label: file.lastPathComponent)
        return true
    }

    private func prefersSavedStream(_ video: Video, offline: Bool, session: PlaybackSession) async throws -> Bool {
        if offline { return true }
        guard !settings.policy.allowsVideo, library.entry(video.id)?.isComplete == true else { return false }
        return try await session.wait { await HLSCachingProxy.shared.pinnedAudioIsOriginal(video: video.id) }
    }

    private func findSource(_ video: Video, prepared: PlayerInfo?, waits: Bool = true) async throws -> ResolvedStream {
        // Без HLS заготовка бесполезна: может быть, лучший ответ уже в пути.
        var known = prepared
        if waits, known?.hlsURL == nil { known = await VideoPreloadCache.shared.pendingPlayer(video.id)?.value }
        try Task.checkCancellation()
        var request = sourceRequest(for: video)
        request.known = known?.hlsURL == nil ? nil : known
        // Приёмник ходит в YouTube мимо прокси, поэтому его адрес проверяется заранее.
        request.trustsFirstHLS = !usesAirPlayRoute
        return try await sourceResolver.resolve(request)
    }

    private func openOnline(_ video: Video, session: PlaybackSession) async throws {
        let cache = VideoPreloadCache.shared
        let prepared = try await session.wait { await cache.prepared(video.id) }
        startup.prepared = prepared.summary
        let tracking = trackingRequest(for: video, prepared: prepared)

        sourceAttempts.beginSearch()
        // Ролик скачан целиком: если YouTube не ответил быстро, играем с диска.
        let limit: Duration? = library.entry(video.id)?.isComplete == true && !usesAirPlayRoute ? .seconds(4) : nil
        let source = try await session.wait {
            guard let limit else { return try await self.findSource(video, prepared: prepared.player) }
            return try await within(limit) { try await self.findSource(video, prepared: prepared.player, waits: false) }
        }
        if source.key.client == .startup {
            try await session.wait { await cache.save(source.info, for: video.id) }
        }
        adoptSource(source, session: session)
        showCaptions(source.info.captionTracks)
        if try await !installSource(source, video: video, session: session) {
            startSourceSearch(video: video, error: nil)
        }
        loadExtras(for: video, info: source.info, prepared: prepared, tracking: tracking, session: session)
    }
}
