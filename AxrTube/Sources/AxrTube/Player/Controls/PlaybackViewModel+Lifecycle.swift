import AVFoundation
import AxrTubeCore

// MARK: - Приложение свернули, открыли, плеер закрыли

extension PlaybackViewModel {
    /// Так начинается и нажатие боковой кнопки: только наблюдаем, звук не трогаем.
    public func handleSceneInactive() {
        noteScene(.inactive, reason: "scene inactive")
        route.record("lifecycle.inactive", isPlaying ? "playing" : "paused")
        if player.currentItem != nil { updateNowPlayingInfo() }
    }

    public func handleBackground() {
        noteScene(.background, reason: "background")
        let allowed = settings.backgroundPlaybackEnabled
        let action = route.interruption.enteredBackground(playbackAllowed: allowed, wasPlaying: isPlaying)
        route.record("lifecycle.background", "\(action)")
        if !allowed { pausePlayback(reason: "background playback disabled") }
    }

    private func noteScene(_ scene: PlaybackSceneState, reason: String) {
        playbackSceneState = scene
        noteAirPlayTimelineTransition()
        synchronizePlaybackTimeFromPlayer(reason: reason)
    }

    /// Возвращает звук, который остановился в фоне сам. Паузу пользователя не снимает.
    public func handleForeground() {
        playbackSceneState = .active
        if resumeCombatIfIdle(userInitiated: false) { return }
        guard let item = player.currentItem, parkedVideoId == nil else { return }
        if itemLifecycleTask == nil { observeItemLifecycle(item) }
        if currentItemIsProxied {
            if route.allowsPlayback { route.reviveLocalServer() } else { Task { await HLSCachingProxy.shared.ensureServerAlive() } }
        }
        synchronizePlaybackTimeFromPlayer(reason: "foreground")
        route.record("lifecycle.foreground", route.interruption.userWantsPlayback ? "playIntent" : "pausedIntent")
        if route.retireMissedSilenceHint() { return }
        guard !videoEnded, !isQualityChangePending, route.allowsPlayback, !leavesReceiverAlone(item) else { return }
        if player.timeControlStatus == .paused {
            requestPlaybackStart(expectedItem: item, reason: "foreground transition")
        }
        // Скорость бывает ненулевой и у зависшего потока: верим только движению часов.
        watchPlaybackProgress(of: item, timeout: startupTimeout)
    }

    /// Возврат в приложение не разрешает запускать приёмник, вставший
    /// по неизвестной причине: следующее касание должно быть «Play».
    private func leavesReceiverAlone(_ item: AVPlayerItem) -> Bool {
        guard route.hasAirPlayAudio, item.status == .readyToPlay else { return false }
        if route.isClassifyingPause { return true }
        guard player.timeControlStatus == .paused, route.zeroRateDecision(for: item) == .preserveUnattributedPause
        else { return false }
        if isPlaying, player.rate == 0, !isLoading, !isScrubbing, pendingSeekTarget == nil {
            route.unattributedAirPlayPause(item: item)
        }
        return true
    }

    /// Закрывает ролик. Элемент остаётся в плеере, чтобы тот же ролик открылся сразу;
    /// `discardItem` убирает и его: файл или кэш сейчас удалят.
    public func stop(discardItem: Bool = false) {
        if settings.historyState == .enabled, duration > 0 {
            let (position, length) = (currentTime, duration)
            Task { await tracker.checkpoint(position: position, duration: length) }
        }
        invalidatePlaybackWork()
        cancelPendingStreamRecovery()
        quality.cancel()
        itemObserverTask?.cancel()
        itemObserverTask = nil
        setSleepTimer(minutes: nil)
        engine.stop()
        if discardItem {
            endStreamCacheSession()
            engine.install(nil)
            moveWatchedOwner(to: nil)
        }
        parkedVideoId = discardItem ? nil : currentVideo?.id
        route.cancelPendingWork()
        route.interruption.userPaused()
        route.audio.deactivate(reason: "player stop")
        clearNowPlayingInfo()
    }
}
