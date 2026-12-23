import AVFoundation
import AxrTubeCore

extension PlaybackViewModel {
    /// Duration belongs to the installed AVPlayerItem, not a particular resolver,
    /// screen or ready-to-play branch. This also covers local files and quality swaps.
    func observeDuration() -> NSKeyValueObservation {
        player.observe(\.currentItem, options: [.initial, .new]) { [weak self] player, _ in
            let item = player.currentItem
            Task { @MainActor [weak self, weak item] in
                guard let self, self.player.currentItem === item else { return }
                if let seek = self.airPlaySeekOwner, seek.item !== item || item == nil {
                    self.cancelVerifiedAirPlaySeek()
                }
                self.durationObserverTask?.cancel()
                self.durationObserverTask = nil
                guard let item else {
                    self.duration = 0
                    return
                }
                self.durationObserverTask = Task { @MainActor [weak self, weak item] in
                    guard let item else { return }
                    for await seconds in item.firstValidDurationStream {
                        guard !Task.isCancelled, let self else { return }
                        self.publishItemDuration(seconds, from: item)
                    }
                }
            }
        }
    }

    func publishItemDuration(_ seconds: TimeInterval, from item: AVPlayerItem) {
        guard player.currentItem === item, seconds.isFinite, seconds > 0 else { return }
        duration = seconds
        updateNowPlayingInfo()
    }
}

/// Native completion means the seek request finished, not that the AirPlay
/// transport is showing the target. Only corroborating item-clock reads commit.
struct AirPlaySeekVerification {
    enum Step: Equatable { case wait, issue, confirmed, timedOut }
    var attempts = 0
    private var lastIssue: Duration?
    private var firstNear: Duration?
    static let deadline = Duration.seconds(15)

    static func tolerance(for target: Double) -> Double { min(2, max(0.15, target * 0.15)) }

    static func canProbe(ready: Bool, ranges: [CMTimeRange], target: CMTime) -> Bool {
        guard ready else { return false }
        return ranges.isEmpty || ranges.contains {
            $0.isValid && $0.duration.seconds > 0 && ($0.containsTime(target) || CMTimeCompare($0.end, target) == 0)
        }
    }

    mutating func step(target: Double, observed: Double, canAttempt: Bool, elapsed: Duration) -> Step {
        guard elapsed < Self.deadline else { return .timedOut }
        let near = observed.isFinite && observed >= 0 && abs(observed - target) <= Self.tolerance(for: target)
        if near {
            if let firstNear, elapsed - firstNear >= .milliseconds(100) { return .confirmed }
            if firstNear == nil { firstNear = elapsed }
        } else {
            firstNear = nil
        }
        guard !near, canAttempt, attempts < 2,
              lastIssue.map({ elapsed - $0 >= .seconds(4) }) ?? true else { return .wait }
        attempts += 1
        lastIssue = elapsed
        return .issue
    }
}

@MainActor
final class AirPlaySeekOwner {
    struct DeferredStart { let intent: UInt; let rate: Float? }
    weak var item: AVPlayerItem?
    let sequence: UInt
    let target: Double
    var holdsStart: Bool
    var deferredStart: DeferredStart?
    var onVerified: (@MainActor (Bool) -> Void)?

    func takeVerificationCallback() -> (@MainActor (Bool) -> Void)? {
        defer { onVerified = nil }
        return onVerified
    }

    init(item: AVPlayerItem, sequence: UInt, target: Double, holdsStart: Bool) {
        self.item = item
        self.sequence = sequence
        self.target = target
        self.holdsStart = holdsStart
    }
}

extension PlaybackViewModel {
    func ownsAirPlaySeek(_ owner: AirPlaySeekOwner) -> Bool {
        airPlaySeekOwner === owner && owner.item != nil && player.currentItem === owner.item
            && seekSequence == owner.sequence
            && pendingSeekTarget == owner.target
    }

    /// Clear only this operation, never another item's/newer explicit seek.
    func cancelVerifiedAirPlaySeek() {
        guard let owner = airPlaySeekOwner else { return }
        airPlaySeekOwner = nil
        if seekSequence == owner.sequence {
            playbackSeekDeadlineTask?.cancel()
            playbackSeekDeadlineTask = nil
            pendingSeekTarget = nil
            owner.item?.cancelPendingSeeks()
        }
        owner.takeVerificationCallback()?(false)
    }

    func cancelDeferredAirPlayStart() {
        airPlaySeekOwner?.deferredStart = nil
        airPlaySeekOwner?.takeVerificationCallback()?(false)
    }

    /// The interruption state machine retains ownership of system-requested
    /// resume. It will recheck its own generation/route and actually start once.
    func deferResumeUntilSeek(_ item: AVPlayerItem, generation intent: UInt,
                              completion: @escaping @MainActor (Bool) -> Void) -> Bool {
        guard let owner = airPlaySeekOwner, ownsAirPlaySeek(owner), owner.item === item,
              owner.holdsStart, owner.deferredStart?.intent == intent,
              route.generation == intent else { return false }
        if owner.onVerified == nil { owner.onVerified = completion }
        return true
    }

    /// Explicit Play can prime receivers which publish seekability only after play.
    /// It does not acknowledge the seek or enable a later, duplicated start.
    func allowExplicitStartDuringVerifiedAirPlaySeek() {
        guard let owner = airPlaySeekOwner, ownsAirPlaySeek(owner) else { return }
        owner.holdsStart = false
        cancelDeferredAirPlayStart()
    }

    func deferStartUntilAirPlaySeek(_ item: AVPlayerItem, rate: Float?) -> Bool {
        guard let owner = airPlaySeekOwner, owner.holdsStart, owner.item === item,
              ownsAirPlaySeek(owner) else { return false }
        if route.allowsPlayback {
            if owner.deferredStart?.intent != route.generation {
                owner.takeVerificationCallback()?(false)
            }
            owner.deferredStart = .init(intent: route.generation, rate: rate)
        }
        return true
    }

    func beginVerifiedAirPlaySeek(_ owner: AirPlaySeekOwner) {
        airPlaySeekOwner = owner
        playbackSeekDeadlineTask = Task { @MainActor [weak self, weak owner] in
            let clock = ContinuousClock()
            let start = clock.now
            var verifier = AirPlaySeekVerification()
            while !Task.isCancelled {
                // Keep the view model / item out of the sleep lifetime.
                do {
                    guard let self, let owner, self.airPlaySeekOwner === owner else { return }
                    guard let item = owner.item, self.ownsAirPlaySeek(owner), self.usesAirPlayRoute else {
                        self.cancelVerifiedAirPlaySeek()
                        return
                    }
                    let cmTarget = CMTime(seconds: owner.target, preferredTimescale: 600)
                    let ranges = item.seekableTimeRanges
                    // With *unknown* ranges we can probe a ready receiver without starting
                    // it at zero. A known range excluding the target is not a valid probe.
                    let available = AirPlaySeekVerification.canProbe(ready: item.status == .readyToPlay,
                        ranges: ranges.map(\.timeRangeValue), target: cmTarget)
                    let observed = item.status == .readyToPlay ? self.player.currentTime().seconds : .nan
                    let step = item.status == .failed ? .timedOut : verifier.step(
                        target: owner.target, observed: observed, canAttempt: available, elapsed: start.duration(to: clock.now))
                    switch step {
                    case .wait: break
                    case .issue:
                        if verifier.attempts > 1 { item.cancelPendingSeeks() }
                        let tolerance = CMTime(seconds: AirPlaySeekVerification.tolerance(for: owner.target), preferredTimescale: 600)
                        self.player.seek(to: cmTarget, toleranceBefore: tolerance, toleranceAfter: tolerance,
                                         completionHandler: { _ in }) // acknowledgement alone is not arrival
                    case .confirmed, .timedOut:
                        let deferred = owner.deferredStart
                        let systemCallback = owner.takeVerificationCallback()
                        // Do not cancel ourselves: the central start method rejects cancelled tasks.
                        self.airPlaySeekOwner = nil
                        self.playbackSeekDeadlineTask = nil
                        self.pendingSeekTarget = nil
                        func bucket(_ t: Double) -> String {
                            guard t.isFinite, t >= 0, t < 864_000 else { return "unknown" }
                            return String(Int(t) / 5 * 5)
                        }
                        self.route.record("airplay.seek.result",
                            "\(step) attempts=\(verifier.attempts) target5=\(bucket(owner.target)) observed5=\(bucket(observed))")
                        if step == .confirmed {
                            self.currentTime = PlaybackPositionPolicy.displayedPosition(observed: observed, duration: self.duration)
                            self.updateNowPlayingPlayback()
                            let sameOwner = deferred?.intent == self.route.generation && self.usesAirPlayRoute
                            // A true system interruption may have re-armed a route hold while
                            // waiting. Its callback must re-authorize that hold on the same TV.
                            if let systemCallback { systemCallback(sameOwner) }
                            else if sameOwner, self.route.allowsPlayback, let deferred {
                                self.requestPlaybackStart(expectedItem: item, rate: deferred.rate, reason: "verified receiver position")
                            }
                        } else {
                            item.cancelPendingSeeks()
                            systemCallback?(false)
                            if self.playbackSceneState == .active {
                                self.toastMessage = "Не удалось перемотать. Попробуйте ещё раз."
                            }
                        }
                        return
                    }
                }
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
        }
    }
}
