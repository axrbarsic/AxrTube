import AVFoundation
import AxrTubeCore

// MARK: - Часы плеера и подписки на AVPlayer

extension PlaybackViewModel {
    func startObservingPlayer() {
        observeClock()
        playerObservations = [observeDuration(), observeSilence(), observeReceiver()]
        setupAudioScopeObserver()
    }

    private func observeClock() {
        let step = CMTime(seconds: CaptionTranscriptPolicy.activeCueObserverInterval, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: step, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.clockAdvanced(to: time.seconds) }
        }
    }

    private func clockAdvanced(to seconds: TimeInterval) {
        sampleWatchedPlayback()
        guard canTrustClock, !sponsors.isJumping else { return }
        // Приёмник на миг показывает ноль: это не повод пропускать вставку в начале ролика.
        if show(seconds) { sponsors.check(at: currentTime) }
        limitCombatBuffer()
        captionsManager.updateCaptionCue(for: currentTime)
        if statsForNerdsVisible { updateStats() }
    }

    /// Пока идёт перемотка или меняется элемент, часы показывают прежнее или чужое время.
    private var canTrustClock: Bool {
        player.currentItem != nil && !isScrubbing && pendingSeekTarget == nil && !isQualityChangePending
    }

    /// Сверяет время с плеером, например после возврата в приложение.
    func synchronizePlaybackTimeFromPlayer(reason: String) {
        guard canTrustClock else { return }
        show(player.currentTime().seconds)
        updateNowPlayingPlayback()
        route.record("timeline.lifecycleSync", reason)
    }

    /// `false`: показанию нельзя верить, на экране осталось прежнее время.
    @discardableResult
    private func show(_ observed: TimeInterval) -> Bool {
        currentTime = PlaybackPositionPolicy.reconciledObservedPosition(
            observed: airPlayObservedPosition(observed), current: currentTime
        )
        return observed.isFinite && currentTime == observed
    }

    private func observeReceiver() -> NSKeyValueObservation {
        player.observe(\.isExternalPlaybackActive, options: .new) { [weak self] _, change in
            guard let active = change.newValue else { return }
            Task { @MainActor in
                guard let self, self.player.isExternalPlaybackActive == active else { return }
                self.route.record("airplay.external.changed", "external=\(active)")
                self.reconcileAirPlayRoute()
            }
        }
    }
}
