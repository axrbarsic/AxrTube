#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore

/// Звонки, наушники и колонки: решает `RouteController`, здесь только ответы на его вопросы.
/// Телевизором занимается `EmbeddedPlayer+Receiver`.
extension EmbeddedPlayer: RouteHost {
    var selectedVideoID: String? { source?.id }
    var hasPlayableSelection: Bool { source != nil }
    var isAirPlaying: Bool { player.isExternalPlaybackActive }
    var prefersAirPlayMixing: Bool { false }
    var positionForReinstall: TimeInterval { time }

    func startForRoute(reason: String, sessionIsActive: Bool) -> Bool {
        guard let item = player.currentItem, item.status == .readyToPlay, route.allowsPlayback,
              sessionIsActive || route.activateSession(reason: reason) else { return false }
        engine.start(rate: speed, immediately: !route.isExternal)
        refreshLockScreen()
        return true
    }

    func takesOverUserPlay() -> Bool { resumesOnPhone() }
    func routeWillPause() {}
    func stopStallWork() { isStalled = false }
    func routeDidSettle() { refreshLockScreen(); report() }
    func routeDidReplaceItem(_ item: AVPlayerItem) { tracks.read(from: item, wanted: language) }

    func reconcileAirPlayRoute() { receiverChanged() }
    func noteAirPlayTimelineTransition() {}
    func suspendAirPlayLocalReturn() {}
    func cancelDeferredAirPlayStart() {}
    func userChosePlay(onPhone: Bool, afterAirPlayLoss: Bool) {}
    func deferResumeUntilSeek(_ item: AVPlayerItem, generation: UInt, completion: @escaping @MainActor (Bool) -> Void) -> Bool { false }
    func captureResumeAnchor(_ item: AVPlayerItem) -> AirPlayResumeAnchor? { nil }
    func verifyResumeAnchor(_ anchor: AirPlayResumeAnchor, item: AVPlayerItem) {}
}
#endif
