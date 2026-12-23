import AVFoundation
import AxrTubeCore

// MARK: - Перемотка

extension PlaybackViewModel {
    /// Быстрые нажатия складываются: каждое считается от цели предыдущего, а не от часов плеера.
    public func seekRelative(seconds: TimeInterval) {
        seek(to: (pendingSeekTarget ?? currentTime) + seconds)
        showControls()
    }

    public func seek(to time: TimeInterval) { seek(to: time, restoring: false) }

    /// Время для экрана: сразу показывает, куда перематывают, не дожидаясь плеера.
    public var shownTime: TimeInterval { isScrubbing ? scrubTime : pendingSeekTarget ?? currentTime }

    // MARK: Ползунок

    public func beginScrubbing() {
        if isScrubbing { return }
        scrubTime = pendingSeekTarget ?? currentTime
        isScrubbing = true
    }

    /// Сам ролик не перематывается, пока палец не отпущен.
    public func updateScrub(to time: TimeInterval) {
        if time.isFinite { scrubTime = time }
    }

    public func commitScrub() {
        guard isScrubbing else { return }
        cancelScrub()
        seek(to: scrubTime)
        showControls()
    }

    public func cancelScrub() { isScrubbing = false }

    // MARK: Исполнение

    /// A restore may defer the automatic start of its replacement. An explicit
    /// seek always wins and a normal scrub on an already-playing item never pauses it.
    func seek(to time: TimeInterval, restoring: Bool) {
        guard time.isFinite, let item = player.currentItem else { return }
        if !restoring { cancelAirPlayTimelineEpisode() }
        let prior = airPlaySeekOwner
        if restoring, let prior, ownsAirPlaySeek(prior) { return }
        let intended = restoring ? (pendingSeekTarget ?? time) : time
        let transfer = prior.flatMap { ownsAirPlaySeek($0) && !isQualityChangePending && usesAirPlayRoute ? $0 : nil }
        let deferred = transfer?.deferredStart
        let systemCallback = transfer?.takeVerificationCallback()
        cancelVerifiedAirPlaySeek()
        breakWatchedContinuity()
        savedPositionToRestore = nil
        let target = duration.isFinite && duration > 0 ? min(max(0, intended), duration) : max(0, intended)
        pendingSeekTarget = target
        if duration > 0, target < duration - 0.5 { videoEnded = false }
        playbackSeekDeadlineTask?.cancel()
        playbackSeekDeadlineTask = nil
        seekSequence &+= 1
        if !restoring { latestExplicitSeek = (seekSequence, target) }
        if isQualityChangePending { return }
        let sequence = seekSequence
        if usesAirPlayRoute {
            let hold = deferred != nil || (target > 2 && (restoring || transfer?.holdsStart == true))
            let owner = AirPlaySeekOwner(item: item, sequence: sequence,
                                         target: target, holdsStart: hold)
            owner.deferredStart = deferred
            owner.onVerified = systemCallback
            beginVerifiedAirPlaySeek(owner)
        } else {
            issuePlaybackSeek(item, sequence: sequence, target: target)
        }
    }

    /// Only local seeks use AVFoundation completion as their success boundary.
    private func issuePlaybackSeek(_ item: AVPlayerItem, sequence: UInt, target: TimeInterval) {
        playbackSeekDeadlineTask = Task { @MainActor [weak self, weak item] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, let item, !Task.isCancelled else { return }
            self.finishPlaybackSeek(item, sequence: sequence, target: target, finished: false,
                                    cancelPending: true)
        }
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self, weak item] finished in
            Task { @MainActor [weak self, weak item] in
                guard let self, let item else { return }
                self.finishPlaybackSeek(item, sequence: sequence, target: target, finished: finished)
            }
        }
    }

    func finishPlaybackSeek(_ item: AVPlayerItem, sequence: UInt, target: TimeInterval,
                            finished: Bool, cancelPending: Bool = false) {
        guard !Task.isCancelled, seekSequence == sequence, player.currentItem === item,
              pendingSeekTarget != nil, airPlaySeekOwner == nil else { return }
        // A local seek may have been submitted immediately before route handoff.
        // Do not accept its late success or repair a different transport underneath it.
        if usesAirPlayRoute, !isQualityChangePending {
            playbackSeekDeadlineTask?.cancel()
            let owner = AirPlaySeekOwner(item: item, sequence: sequence,
                                         target: target, holdsStart: false)
            beginVerifiedAirPlaySeek(owner)
            return
        }
        if !cancelPending { playbackSeekDeadlineTask?.cancel() }
        playbackSeekDeadlineTask = nil
        guard !isQualityChangePending else { return }
        pendingSeekTarget = nil
        if cancelPending { item.cancelPendingSeeks() }
        if finished {
            let seconds = player.currentTime().seconds
            currentTime = PlaybackPositionPolicy.displayedPosition(observed: seconds.isFinite ? seconds : target,
                                                                  duration: duration)
            synchronizePlaybackTimeFromPlayer(reason: "seek completed")
        } else if !repairLocalTransport(item, seekTo: target), playbackSceneState == .active {
            toastMessage = "Не удалось перемотать. Попробуйте ещё раз."
        }
    }
}
