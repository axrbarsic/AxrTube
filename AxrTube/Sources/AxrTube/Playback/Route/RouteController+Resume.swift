import AVFoundation
import AxrTubeCore

// MARK: - Возврат звука

extension RouteController {
    /// Возвращает звук после разрешённого системой конца прерывания. Чужое
    /// приложение отпускает звук не сразу, поэтому попыток несколько.
    func resumeAfterInterruption(generation: UInt, reason: String) {
        guard !interruption.pendingResumeAwaitsSeek else { return }
        resumeTask?.cancel()
        resumeTask = nil
        endBackgroundTime()
        guard let item = player.currentItem else {
            interruption.cancelPendingResume()
            return
        }
        guard interruption.mayResumeOnOutput(externalPort: audio.airPlayPort) else {
            record("airplay.resume.waitForRoute", "neverResumeOnLocalSpeaker")
            return
        }
        let anchor = host?.captureResumeAnchor(item)
        let delays = retryDelays
        beginBackgroundTime()
        let held = backgroundTime
        resumeTask = Task { [weak self, weak item] in
            guard let self else { return }
            defer {
                if self.backgroundTime == held { self.endBackgroundTime() }
                if !Task.isCancelled, self.generation == generation { self.resumeTask = nil }
            }
            for attempt in 0...delays.count {
                if attempt > 0 { try? await Task.sleep(for: delays[attempt - 1]) }
                guard let item, !Task.isCancelled, self.player.currentItem === item,
                      self.interruption.acceptsPendingResume(generation: generation) else {
                    self.record("interruption.resume.cancelled", "staleOrUserAction attempt=\(attempt)")
                    return
                }
                switch self.tryResume(item, generation: generation, reason: reason) {
                case .retry: continue
                case .stop: return
                case .started:
                    if let anchor { self.host?.verifyResumeAnchor(anchor, item: item) }
                    return
                }
            }
            guard !Task.isCancelled, self.interruption.acceptsPendingResume(generation: generation) else { return }
            self.interruption.cancelPendingResume()
            self.engine.pause()
            self.record("interruption.resume.exhausted", "stayPaused attempts=\(delays.count + 1)")
        }
    }

    private enum Attempt { case started, retry, stop }

    private func tryResume(_ item: AVPlayerItem, generation: UInt, reason: String) -> Attempt {
        guard interruption.mayResumeOnOutput(externalPort: audio.airPlayPort) else { return .stop }
        guard activateSession(reason: reason) else { return .retry }
        let heldPort = interruption.externalRouteWasLost ? audio.airPlayPort : nil
        guard interruption.authorizePendingResume(generation: generation, externalPort: audio.airPlayPort) else {
            return .stop
        }
        if startAudible(reason: reason, sessionIsActive: true, automatic: true) {
            return interruption.completePendingResume(generation: generation) ? .started : .stop
        }
        if let heldPort, interruption.acceptsPendingResume(generation: generation) {
            interruption.noteExternalRouteLoss(port: heldPort)
        }
        let waitsForSeek = host?.deferResumeUntilSeek(item, generation: generation) { [weak self, weak item] verified in
            guard let self, let item, self.player.currentItem === item,
                  self.interruption.acceptsPendingResume(generation: generation) else { return }
            self.interruption.setResumeAwaitingSeek(false, generation: generation)
            guard verified else {
                self.interruption.cancelPendingResume()
                return
            }
            // Прошло время: сессию надо включить заново.
            self.resumeAfterInterruption(generation: generation, reason: "verified AirPlay resume seek")
        }
        guard waitsForSeek == true else { return .retry }
        interruption.setResumeAwaitingSeek(true, generation: generation)
        return .stop
    }

    @discardableResult
    func startAudible(reason: String, sessionIsActive: Bool = false, automatic: Bool = false) -> Bool {
        guard player.currentItem != nil, allowsPlayback, let host,
              host.startForRoute(reason: reason, sessionIsActive: sessionIsActive) else {
            record("recovery.resume.rejected", reason)
            return false
        }
        if automatic { automaticResumeCount &+= 1 }
        record("recovery.resume.commanded", reason)
        scheduleVerification(reason: reason)
        reviveLocalServer()
        return true
    }

    // MARK: - Проверка, что звук действительно пошёл

    private func scheduleVerification(reason: String) {
        verificationTask?.cancel()
        guard let item = player.currentItem else { return }
        let token = generation
        let wasExternal = isExternal || host?.isAirPlaying == true
        verificationTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, let item, !Task.isCancelled else { return }
            self.verifyResume(reason: reason, token: token, item: item, wasExternal: wasExternal)
        }
    }

    func verifyResume(reason: String, token: UInt, item: AVPlayerItem, wasExternal: Bool) {
        guard player.currentItem === item, generation == token,
              engine.state.isPlaying, !isInterrupted else { return }
        let failed = player.status == .failed || item.status == .failed
        if audio.hasOutput, player.rate > 0, player.timeControlStatus != .paused, !failed {
            record("recovery.verify.transportHealthy", reason)
            return
        }
        // Приёмник договаривается дольше; настоящий отказ увидит сторож продвижения.
        if !failed, wasExternal || isExternal || host?.isAirPlaying == true {
            record("airplay.resume.waitForReceiver", "preserveItem")
            return
        }
        engine.pause()
        guard audio.hasOutput, repairedGeneration != token else {
            interruption.invalidatePendingRecovery()
            record("recovery.verify.failed", "stayPaused")
            return
        }
        repairedGeneration = token
        record("recovery.verify.repairGraph", reason)
        reinstallItem(reason: "\(reason) graph repair", resume: true)
    }

    /// Новый элемент с тем же содержимым: так AVPlayer заново создаёт звуковой тракт.
    func reinstallItem(reason: String, resume: Bool, from address: URL? = nil) {
        guard let old = player.currentItem, let host else { return }
        let token = generation
        let session = engine.session
        let position = max(0, host.positionForReinstall)
        let item = address.map(AVPlayerItem.init(url:)) ?? AVPlayerItem(asset: old.asset)
        item.preferredForwardBufferDuration = old.preferredForwardBufferDuration
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = old.canUseNetworkResourcesForLiveStreamingWhilePaused
        item.audioTimePitchAlgorithm = old.audioTimePitchAlgorithm
        // Настоящий конец: без него после ролика шла бы тишина.
        item.forwardPlaybackEndTime = old.forwardPlaybackEndTime
        item.audioMix = old.audioMix
        item.videoComposition = old.videoComposition

        verificationTask?.cancel()
        engine.pause()
        engine.reinstall(item)
        host.routeDidReplaceItem(item)
        record("recovery.graph.rebuilt", reason)

        let finish: @MainActor () -> Void = { [weak self, weak item] in
            guard let self, let item, self.player.currentItem === item, session.isActive,
                  self.generation == token else { return }
            if resume, !self.isInterrupted, !self.interruption.mediaServicesAreLost {
                self.startAudible(reason: reason)
            } else {
                self.engine.pause()
            }
        }
        guard position > 0 else { return finish() }
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { finished in
            // Прерванная перемотка принадлежит более новой команде.
            if finished { Task { @MainActor in finish() } }
        }
    }

    // MARK: - Время в фоне

    private func beginBackgroundTime() {
        guard backgroundTime == nil else { return }
        backgroundTime = audio.beginBackgroundTime { [weak self] in
            self?.resumeTask?.cancel()
            self?.endBackgroundTime()
            self?.record("interruption.resume.expired", "stayPaused")
        }
    }

    func endBackgroundTime() {
        guard let id = backgroundTime else { return }
        backgroundTime = nil
        audio.endBackgroundTime(id)
    }
}
