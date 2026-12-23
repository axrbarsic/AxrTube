import Foundation

/// A receiver-safe item remains playable on the phone. Losing either route
/// signal is not a request to replace it. Only an explicit change of stream
/// mode can require the phone-only cache again.
struct AirPlayReturnCoordinator {
    private struct ModeRequest {
        let videoID: String
        let generation: UInt
        let baseline: Bool
        var wanted: Bool
        var localIntent: Bool
    }

    private var request: ModeRequest?
    private(set) var transition: UUID?
    enum ReceiverEvent { case unchanged, dropped, sameReceiverReturned }
    // In-memory only. Never persist the receiver identifier or put it in logs.
    private var receiver: (video: String, generation: UInt, port: String, missing: Bool)?

    mutating func reset() { self = Self() }

    mutating func observeReceiver(videoID: String, generation: UInt, port: String?) -> ReceiverEvent {
        if let receiver, receiver.video != videoID || receiver.generation != generation { self.receiver = nil }
        guard let port, !port.isEmpty else {
            guard let old = receiver, !old.missing else { return .unchanged }
            receiver = (videoID, generation, old.port, true)
            return .dropped
        }
        let returned = receiver?.missing == true && receiver?.port == port
        receiver = (videoID, generation, port, false)
        return returned ? .sameReceiverReturned : .unchanged
    }

    mutating func requestMode(videoID: String, generation: UInt, from: Bool, to: Bool, onPhone: Bool) {
        if let request, request.videoID != videoID || request.generation != generation { self.request = nil }
        let baseline = request?.baseline ?? from
        guard baseline != to else {
            request = nil  // several taps came back to the installed mode
            return
        }
        request = ModeRequest(videoID: videoID, generation: generation, baseline: baseline, wanted: to, localIntent: onPhone)
    }

    mutating func userChosePhone(videoID: String, generation: UInt) {
        guard request?.videoID == videoID, request?.generation == generation else { return }
        request?.localIntent = true
    }

    /// The external master can play picture and sound; an existing audio-only
    /// choice may need its filtered local master when the user *chooses* local Play.
    mutating func rememberLocalAudioOnly(_ wanted: Bool, videoID: String, generation: UInt) {
        guard wanted, request?.videoID != videoID || request?.generation != generation else { return }
        requestMode(videoID: videoID, generation: generation, from: false, to: true, onPhone: false)
    }

    mutating func suspendLocalIntent() { request?.localIntent = false }

    func shouldReturnToLocal(videoID: String, generation: UInt, audioOnly: Bool, external: Bool, interrupted: Bool) -> Bool {
        guard !external, !interrupted, let request else { return false }
        return request.localIntent && request.videoID == videoID && request.generation == generation && request.wanted == audioOnly
    }

    mutating func begin(_ id: UUID) { transition = id }

    mutating func finish(_ id: UUID, installedMode: Bool?) {
        guard transition == id else { return }
        transition = nil
        if let installedMode, request?.wanted == installedMode {
            request = nil
        } else {
            // No usable local copy, or the receiver came back. Do not loop.
            suspendLocalIntent()
        }
    }

    /// During asynchronous cache startup the old AVPlayer can briefly
    /// report zero. A subsequently completed user seek is authoritative,
    /// including a deliberate jump to zero.
    static func handoffPosition(pending: TimeInterval?, trusted: TimeInterval?, captured: TimeInterval,
                                observed: TimeInterval, newSeek: Bool) -> TimeInterval? {
        if let pending, pending.isFinite, pending >= 0 { return pending }
        // A finished newer seek invalidates the old captured anchor entirely.
        if newSeek {
            if observed.isFinite, observed >= 0 { return observed }
            if let trusted, trusted.isFinite, trusted >= 0 { return trusted }
            return nil
        }
        if let trusted, trusted.isFinite, trusted >= 0 { return trusted }
        let anchor = captured.isFinite ? max(0, captured) : 0
        guard observed.isFinite, observed >= 0 else { return anchor }
        // A jump back across the chapter during a cache handoff is not forward
        // media progress. Keep subsecond clock jitter and normal playback.
        return anchor - observed > 2 ? anchor : observed
    }
}
