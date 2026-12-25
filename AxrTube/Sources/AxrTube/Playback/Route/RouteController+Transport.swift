import AVFoundation
import AxrTubeCore

/// Свидетельство, что элемент на приёмнике остановился из-за сети, а не паузы.
struct AirPlayStall {
    let item: ObjectIdentifier
    let session: UInt
    let generation: UInt
    let instant: ContinuousClock.Instant
}

// MARK: - Команды пользователя и паузы неизвестного происхождения

extension RouteController {
    func userPause(reason: String) {
        host?.cancelDeferredAirPlayStart()
        host?.stopStallWork()
        host?.routeWillPause()
        cancelPendingWork()
        interruption.userPaused()
        engine.pause()
        record("user.pause", reason)
    }

    func userPlay(reason: String) {
        guard let host else { return }
        dropPendingSilenceHint()
        resumeTask?.cancel()
        cancelPauseClassification()
        endBackgroundTime()
        if host.takesOverUserPlay() { return }
        // Сначала сессия: иначе Play не вернёт звук после прерывания без «ended».
        guard let item = player.currentItem, host.hasPlayableSelection, !interruption.mediaServicesAreLost,
              activateSession(reason: reason) else {
            engine.pause()
            record("user.play.rejected", reason)
            return
        }
        let missedEnd = isInterrupted
        _ = interruption.userRequestedPlay()
        observeOutput()
        host.userChosePlay(onPhone: !isExternal, afterAirPlayLoss: lostAirPlayDuringInterruption)
        forgetAirPlayLoss()
        if missedEnd { record("interruption.manualRecovery", reason) }
        let anchor = hasAirPlayAudio ? host.captureResumeAnchor(item) : nil
        if startAudible(reason: reason, sessionIsActive: true), let anchor, player.currentItem === item {
            host.verifyResumeAnchor(anchor, item: item)
        }
    }

    /// Пауза с экрана блокировки или наушников. Диктовка шлёт такую же прямо
    /// перед прерыванием, поэтому намерением пользователя она станет чуть позже.
    func remotePause(reason: String) {
        classifyPause(reason: reason, stoppedOnReceiver: nil)
    }

    /// Приёмник остановился сам, и данные тут ни при чём.
    func unattributedAirPlayPause(item: AVPlayerItem) {
        classifyPause(reason: "AirPlay item stopped without buffer evidence", stoppedOnReceiver: item)
    }

    func cancelPauseClassification() {
        pauseClassification?.task.cancel()
        pauseClassification = nil
    }

    private func classifyPause(reason: String, stoppedOnReceiver item: AVPlayerItem?) {
        if isInterrupted {
            userPause(reason: reason)
            return
        }
        host?.routeWillPause()
        host?.stopStallWork()
        verificationTask?.cancel()
        resumeTask?.cancel()
        cancelPauseClassification()
        // Приёмник уже стоит: ещё одна команда ему не нужна.
        if item == nil { engine.pause() } else { engine.noteStopped() }
        record("pause.pendingClassification", reason)
        let token = generation
        let id = UUID()
        let isReceiver = item != nil
        pauseClassification = (id, Task { [weak self, weak item, pauseClassificationDelay] in
            try? await Task.sleep(for: pauseClassificationDelay)
            guard let self, self.pauseClassification?.id == id else { return }
            self.pauseClassification = nil
            guard !Task.isCancelled, self.generation == token, !self.isInterrupted else { return }
            if isReceiver, !self.stillStopped(item) { return }
            self.interruption.userPaused()
            self.record("pause.classifiedUser", reason)
        })
    }

    /// Приёмник мог за это время пойти сам или сообщить о нехватке данных.
    private func stillStopped(_ item: AVPlayerItem?) -> Bool {
        guard let item, player.currentItem === item, hasAirPlayAudio else { return false }
        guard player.timeControlStatus == .paused else {
            if player.rate > 0, player.timeControlStatus == .playing { engine.noteAdvancing() }
            return false
        }
        return !hasRecentStall(for: item)
    }

    // MARK: - Нехватка данных на приёмнике

    func noteStall(for item: AVPlayerItem) {
        guard hasAirPlayAudio, item.status == .readyToPlay else { return }
        recentStall = AirPlayStall(item: ObjectIdentifier(item), session: engine.session.number,
                                   generation: generation, instant: .now)
    }

    func hasRecentStall(for item: AVPlayerItem) -> Bool {
        guard hasAirPlayAudio, let stall = recentStall, stall.item == ObjectIdentifier(item),
              stall.session == engine.session.number, stall.generation == generation else { return false }
        return stall.instant.duration(to: .now) <= .seconds(1)
    }

    /// Почему встал готовый элемент на приёмнике.
    func zeroRateDecision(for item: AVPlayerItem) -> AirPlayZeroRatePolicy.Decision {
        AirPlayZeroRatePolicy.decide(
            airPlayAudioOutput: hasAirPlayAudio, itemReady: item.status == .readyToPlay,
            timeControl: player.timeControlStatus, waitingReason: player.reasonForWaitingToPlay,
            bufferIsEmpty: item.isPlaybackBufferEmpty, recentMatchingStall: hasRecentStall(for: item)
        )
    }
}
