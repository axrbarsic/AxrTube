import AxrTubeCore

// MARK: - Настройки изменились

extension PlaybackViewModel {
    public func updateSettings(_ new: AppSettings) {
        let old = settings
        settings = new
        updateSkippedParts()
        // В боевом режиме звук на приёмник отдаёт сам iPhone: кэш телефона приёмнику недоступен.
        let external = new.policy.allowsVideo
        if player.allowsExternalPlayback != external { player.allowsExternalPlayback = external }
        if old.policy != new.policy, reopenAfterPolicyChange() { return }
        applyAudioOnlyDecision(
            userRequestedMode: old.audioOnlyMode != new.audioOnlyMode || old.dataSaver != new.dataSaver
        )
    }

    /// Боевой режим берёт другой источник, поэтому ролик открывается заново с того же места.
    private func reopenAfterPolicyChange() -> Bool {
        combatRecovery.reset()
        combatHeadTask?.cancel()
        upNextPrefetchedFor = nil
        if parkedVideoId != nil {
            endStreamCacheSession()
            engine.install(nil)
            parkedVideoId = nil
            return false
        }
        guard let currentVideo, !videoEnded, player.currentItem != nil || isLoading || error != nil else { return false }
        let position = pendingSeekTarget ?? modeResumePosition ?? savedPositionToRestore ?? currentTime
        selectVideo(currentVideo, recordHistory: false, switchingAt: position)
        applyAudioOnlyDecision()
        return true
    }
}
