import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Player")

// MARK: - Плеер замолчал сам

extension PlaybackViewModel {
    /// Без этого кнопка показывала бы «Пауза», когда звука уже нет: например, вынули наушники.
    func observeSilence() -> NSKeyValueObservation {
        player.observe(\.rate, options: .new) { [weak self] player, change in
            guard let rate = change.newValue else { return }
            let item = player.currentItem
            Task { @MainActor [weak item] in
                guard let self, self.player.currentItem === item else { return }
                if self.player.rate > 0, self.enforcePlaybackAuthority() {
                    self.route.record("rate.unauthorized.blocked", "interruptionOrUserPauseWins")
                } else if rate == 0 {
                    await self.investigateSilence(of: item)
                }
            }
        }
    }

    private var isSilentUnexpectedly: Bool {
        isPlaying && !isQualityChangePending && !route.isInterrupted
    }

    private func investigateSilence(of item: AVPlayerItem?) async {
        // В последнюю секунду это просто конец ролика, о нём придёт отдельное событие.
        let isEnding = duration > 0 && currentTime >= duration - 1
        guard isSilentUnexpectedly, !isLoading, !isEnding else { return }
        let (session, command, onReceiver) = (session, route.generation, route.hasAirPlayAudio)
        noteAirPlayTimelineTransition()
        route.record("rate.zero.pendingClassification", "waitForSystemAudioEvent")
        // Ноль приходит раньше уведомления о звонке. Даём системе объяснить тишину:
        // её событие сменит `route.generation`.
        try? await Task.sleep(for: .milliseconds(150))
        guard route.generation == command, session.isActive, player.currentItem === item,
              player.rate == 0, isSilentUnexpectedly else {
            route.record("rate.zero.classificationCancelled", "systemAudioEventWon")
            return
        }
        // Приёмник пропал: его тишина не повод включать динамик телефона.
        if onReceiver, !route.hasAirPlayAudio { return }
        if let item, receiverExplainsSilence(of: item) { return }
        if PlaybackLifecyclePolicy.shouldRunStallRecovery(
            scene: playbackSceneState, hasTrueAudioInterruption: route.isInterrupted
        ) {
            recoverFromSilence(item)
        } else {
            resumeAfterSceneChange(item)
        }
    }

    private func receiverExplainsSilence(of item: AVPlayerItem) -> Bool {
        guard route.hasAirPlayAudio, item.status == .readyToPlay else { return false }
        let decision = route.zeroRateDecision(for: item)
        route.record("airplay.rate.zero.classified", "\(decision)")
        switch decision {
        case .preserveUnattributedPause: route.unattributedAirPlayPause(item: item)
        case .leavePlayerAlone: break
        case .useExistingRecovery: return false
        }
        return true
    }

    /// Блокировка телефона не портит элемент: достаточно снова дать скорость.
    private func resumeAfterSceneChange(_ item: AVPlayerItem?) {
        route.record("rate.zero.sceneTransition", "preserveItemSessionNowPlaying")
        let anchor = item.flatMap(captureResumeAnchor)
        if requestPlaybackStart(reason: "scene or buffer recovery"), let anchor, let item {
            verifyResumeAnchor(anchor, item: item)
        }
        updateNowPlayingInfo()
    }

    private func recoverFromSilence(_ item: AVPlayerItem?) {
        engine.noteStopped()
        route.record("rate.zero.confirmedStall", "stallRecovery")
        log.error("[stall] замолчал на \(Int(currentTime)) с из \(Int(duration))")
        updateNowPlayingPlayback()
        if let item { beginStallRecovery(item: item, source: "rateObserver") }
    }
}
