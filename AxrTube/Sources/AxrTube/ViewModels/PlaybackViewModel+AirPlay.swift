import AVFoundation
import AxrTubeCore

extension PlaybackViewModel {
    var usesAirPlayRoute: Bool { route.isExternal }

    func reconcileAirPlayRoute() {
        let selected = usesAirPlayRoute
        var physical: AirPlayReturnCoordinator.ReceiverEvent = .unchanged
        route.observeOutput()
        if let id = currentVideo?.id {
            physical = airPlayReturnCoordinator.observeReceiver(
                videoID: id, generation: session.number, port: route.audio.airPlayPort)
        }
        if selected != isAirPlaying || physical != .unchanged {
            noteAirPlayTimelineTransition(confirmedExternalReturn: physical == .sameReceiverReturned)
        }
        guard selected != isAirPlaying else { return }
        isAirPlaying = selected
        if selected || route.isInterrupted { suspendAirPlayLocalReturn() }
        if selected, let item = player.currentItem, handOffPrivateAsset(item) { return }
        if !selected, let id = currentVideo?.id, returnFromExternalVideoID == id {
            route.record("airplay.source.retained", "route loss alone does not replace the item")
        }
        applyAudioOnlyDecision()
    }

    /// A returned receiver or a real system interruption revokes a queued
    /// phone-only rebuild, never an unrelated quality selection.
    func suspendAirPlayLocalReturn() {
        airPlayReturnCoordinator.suspendLocalIntent()
        guard let id = airPlayReturnCoordinator.transition, modeRebuildID == id else { return }
        cancelStreamTransition()
    }

    /// Only explicit local Play may release a mode choice queued on the TV.
    /// This hook itself never resumes playback or reselects an output.
    func applyAirPlayLocalPlayIntent() {
        guard !usesAirPlayRoute, !route.isInterrupted, !route.interruption.externalRouteWasLost,
              let id = currentVideo?.id, returnFromExternalVideoID == id else { return }
        airPlayReturnCoordinator.userChosePhone(videoID: id, generation: session.number)
        applyAudioOnlyDecision()
    }

    func handOffPrivateAsset(_ item: AVPlayerItem) -> Bool {
        guard usesAirPlayRoute, !route.isInterrupted, settings.policy.allowsVideo, parkedVideoId == nil,
              player.currentItem === item, currentVideo != nil else { return false }
        if currentItemIsProxied {
            applyAudioOnlyDecision()
            return modeRebuildID != nil
        }
        return false
    }
}
