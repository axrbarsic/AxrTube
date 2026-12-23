import AVFoundation
import AxrTubeCore

// MARK: - Что плеер делает по просьбе RouteController

extension PlaybackViewModel: RouteHost {
    var selectedVideoID: String? { currentVideo?.id }
    var hasPlayableSelection: Bool { currentVideo != nil && parkedVideoId == nil }
    var prefersAirPlayMixing: Bool { settings.airPlayMixesWithOtherAudio }

    func startForRoute(reason: String, sessionIsActive: Bool) -> Bool {
        if videoEnded {
            videoEnded = false
            seek(to: 0)
        }
        return requestPlaybackStart(reason: reason, sessionAlreadyActivated: sessionIsActive)
    }

    func takesOverUserPlay() -> Bool {
        return resumeCombatIfIdle(userInitiated: true)
    }

    func routeWillPause() {
        breakWatchedContinuity()
        guard settings.historyState == .enabled, let video = currentVideo else { return }
        let position = airPlayHandoffPosition() ?? player.currentTime().seconds
        let length = duration
        guard position.isFinite, length.isFinite, length > 0 else { return }
        Task {
            await VideoStateStore.shared.savePassiveCheckpoint(videoId: video.id, position: position, duration: length)
        }
    }

    func stopStallWork() {
        cancelStallRecovery()
        cancelPlaybackProgressWatch()
    }

    func routeDidSettle() {
        setupRemoteCommandCenter()
        if player.currentItem != nil { updateNowPlayingInfo() }
    }

    func routeDidReplaceItem(_ item: AVPlayerItem) { observeItemLifecycle(item) }

    var positionForReinstall: TimeInterval {
        pendingSeekTarget ?? savedPositionToRestore ?? airPlayHandoffPosition() ?? currentTime
    }

    func userChosePlay(onPhone: Bool, afterAirPlayLoss: Bool) {
        allowExplicitStartDuringVerifiedAirPlaySeek()
        guard onPhone else { return }
        applyAirPlayLocalPlayIntent()
        // iOS не позволяет приложению само вернуть приёмник, поэтому говорим об этом прямо.
        if afterAirPlayLoss { toastMessage = "AirPlay отключился: звук идёт с iPhone. Выберите приёмник снова" }
    }
}
