import AVFoundation
import AxrTubeCore

/// An unchanged VOD can report clocks from the start while its AirPlay output
/// rebinds. Only an observed route/transport transition can protect the clock.
/// Identity includes the concrete item *and* the user's seek epoch: neither a
/// new selection nor a remote/user seek may inherit a previous position.
struct AirPlayVODTimeline {
    struct Owner: Equatable {
        let video: String
        let item: ObjectIdentifier
        let playback: UInt
        let seek: UInt
    }
    struct Sample: Equatable {
        let position: TimeInterval
        var correction: TimeInterval? = nil
    }
    private struct Window {
        let owner: Owner
        let began: TimeInterval
        var anchor: TimeInterval
        var low: TimeInterval?
        var suspect = false
        var mayCorrect = false
        var issued = false
    }
    private var window: Window?
    private var lastGood: (owner: Owner, position: TimeInterval, at: TimeInterval)?
    private var unconfirmedLowSince: TimeInterval?
    static let windowLength: TimeInterval = 10
    static func supportsVOD(isLive: Bool, duration: TimeInterval) -> Bool {
        !isLive && duration.isFinite && duration > 0
    }
    static func canAnchor(position: TimeInterval, duration: TimeInterval) -> Bool {
        position.isFinite && duration.isFinite && position >= 3 && position < duration - 2
    }

    static func suspicious(_ observed: TimeInterval, after anchor: TimeInterval) -> Bool {
        observed.isFinite && observed >= 0 && observed <= min(12, anchor * 0.25)
            && anchor - observed >= 3
    }

    private mutating func prune(_ owner: Owner, _ now: TimeInterval) {
        if let lastGood, lastGood.owner != owner { self.lastGood = nil; unconfirmedLowSince = nil }
        if let episode = window, episode.owner != owner || now - episode.began >= Self.windowLength {
            // Do not repeatedly rearm an unverified old position from noisy
            // route notifications. Once expired, report the actual transport.
            if episode.suspect { lastGood = nil }
            window = nil
        }
    }

    @discardableResult
    mutating func begin(owner: Owner, observed: TimeInterval, duration: TimeInterval,
                        now: TimeInterval) -> TimeInterval? {
        prune(owner, now)
        if let window { return window.anchor } // Same episode never extends its own lifetime.
        let prior = lastGood.flatMap { now - $0.at <= Self.windowLength ? $0.position : nil }
        // Prefer a valid real clock unless it is one of this receiver's
        // origin-like transition readings; do not estimate elapsed time.
        let position: TimeInterval
        if let prior, !observed.isFinite || observed < 0 || Self.suspicious(observed, after: prior) {
            position = prior
        } else {
            position = observed
        }
        guard Self.canAnchor(position: position, duration: duration) else { return nil }
        window = Window(owner: owner, began: now, anchor: position)
        return position
    }

    mutating func protectedPosition(owner: Owner, now: TimeInterval) -> TimeInterval? {
        prune(owner, now)
        return window?.anchor
    }

    mutating func permitCorrection(owner: Owner, now: TimeInterval) {
        prune(owner, now)
        window?.mayCorrect = true
    }

    mutating func observe(owner: Owner, observed: TimeInterval, duration: TimeInterval,
                          now: TimeInterval, external: Bool, playing: Bool, anchorSeekable: Bool) -> Sample {
        prune(owner, now)
        guard let active = window else {
            // Callback ordering is not guaranteed: keep the previous *candidate*
            // briefly if a low tick arrives before a route notification. Without
            // a transition, never change the displayed time or issue a seek.
            if external && playing && observed.isFinite && observed >= 0 {
                if let good = lastGood, Self.suspicious(observed, after: good.position) {
                    if unconfirmedLowSince == nil { unconfirmedLowSince = now }
                    if now - (unconfirmedLowSince ?? now) < 1.5 { return Sample(position: observed) }
                }
                unconfirmedLowSince = nil
                if Self.canAnchor(position: observed, duration: duration) {
                    lastGood = (owner, observed, now)
                } else {
                    lastGood = nil
                }
            }
            return Sample(position: observed)
        }
        guard observed.isFinite && observed >= 0 else {
            window?.low = nil
            return Sample(position: active.anchor)
        }
        guard Self.suspicious(observed, after: active.anchor) else {
            // A small receiver lag, normal progress, or an unrelated jump is not
            // a restart. Keep watching a healthy item until the bounded transition
            // ends; after recovery discard the episode immediately.
            if active.suspect || observed < active.anchor - 2
                || !Self.canAnchor(position: observed, duration: duration) {
                window = nil
            } else if playing && observed > active.anchor {
                window?.anchor = observed
            }
            unconfirmedLowSince = nil
            if (external || active.suspect) && playing && Self.canAnchor(position: observed, duration: duration) {
                lastGood = (owner, observed, now)
            } else if observed < active.anchor - 2 || !Self.canAnchor(position: observed, duration: duration) {
                lastGood = nil
            }
            return Sample(position: observed)
        }
        window?.suspect = true
        guard external && playing else {
            window?.low = nil
            return Sample(position: active.anchor)
        }
        window?.low = min(active.low ?? observed, observed)
        guard active.mayCorrect, !active.issued, anchorSeekable,
              let low = active.low, observed - low >= 0.08 else {
            return Sample(position: active.anchor)
        }
        window?.issued = true
        return Sample(position: active.anchor, correction: active.anchor)
    }
}

enum AirPlayAudioMixingPolicy {
    static func allowsMixing(
        preferenceEnabled: Bool,
        airPlayOutputActive: Bool,
        usesDefaultRouteSharing: Bool
    ) -> Bool {
        // The session's real audio output is authoritative. AVPlayer's
        // external-video transfer flag does not describe this audio route.
        preferenceEnabled && airPlayOutputActive && usesDefaultRouteSharing
    }
}

enum AirPlayRoutePausePolicy {
    // A configuration notification can arrive between rate KVO and the
    // delayed pause decision. Don't invalidate that decision on a ready,
    // paused AirPlay item or a pending remote pause on the same output.
    static func preservePauseWindow(
        airPlay: Bool, ready: Bool, paused: Bool, playingIntent: Bool, pendingPause: Bool
    ) -> Bool {
        airPlay && (pendingPause || (ready && paused && playingIntent))
    }
}

enum AirPlayZeroRatePolicy {
    enum Decision: Equatable {
        case useExistingRecovery
        case leavePlayerAlone
        case preserveUnattributedPause
    }

    static func decide(
        airPlayAudioOutput: Bool,
        itemReady: Bool,
        timeControl: AVPlayer.TimeControlStatus,
        waitingReason: AVPlayer.WaitingReason?,
        bufferIsEmpty: Bool,
        recentMatchingStall: Bool
    ) -> Decision {
        guard airPlayAudioOutput, itemReady else { return .useExistingRecovery }
        // A delayed stall notification cannot invalidate an already recovered player.
        if timeControl == .playing { return .leavePlayerAlone }
        let playerWaiting = timeControl == .waitingToPlayAtSpecifiedRate
        let knownBufferWait = playerWaiting && (waitingReason == .toMinimizeStalls || waitingReason == .evaluatingBufferingRate)
        if recentMatchingStall || knownBufferWait || (playerWaiting && bufferIsEmpty) {
            return .useExistingRecovery
        }
        // Empty or waiting metadata alone may be stale on a paused item.
        return timeControl == .paused ? .preserveUnattributedPause : .leavePlayerAlone
    }
}

/// Место на приёмнике, к которому надо вернуться после возобновления.
struct AirPlayResumeAnchor {
    let owner: AirPlayVODTimeline.Owner
    let generation: UInt
}

extension PlaybackViewModel {
    private func airPlayTimelineOwner(_ item: AVPlayerItem) -> AirPlayVODTimeline.Owner? {
        guard player.currentItem === item, item.status == .readyToPlay,
              !isLoading, !isQualityChangePending, !isScrubbing,
              pendingSeekTarget == nil, !videoEnded, !loopsCurrentItem, !settings.loopEnabled,
              let video = currentVideo, parkedVideoId == nil,
              AirPlayVODTimeline.supportsVOD(isLive: video.isLive, duration: item.duration.seconds) else { return nil }
        return .init(video: video.id, item: ObjectIdentifier(item), playback: session.number, seek: seekSequence)
    }

    /// Stage the last actual clock on a real external-output episode only.
    /// This operation never seeks, changes the route or asks the player to start.
    func noteAirPlayTimelineTransition() { noteAirPlayTimelineTransition(confirmedExternalReturn: false) }

    func noteAirPlayTimelineTransition(confirmedExternalReturn: Bool) {
        guard usesAirPlayRoute || isAirPlaying, let item = player.currentItem,
              let owner = airPlayTimelineOwner(item) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let hadEpisode = airPlayVODTimeline.protectedPosition(owner: owner, now: now) != nil
        _ = airPlayVODTimeline.begin(owner: owner, observed: item.currentTime().seconds,
            duration: item.duration.seconds, now: now)
        // The route owner has matched the receiver before passing this flag.
        // A generic external-video KVO event or a newly selected TV is not proof.
        if confirmedExternalReturn && hadEpisode && route.hasAirPlayAudio {
            airPlayVODTimeline.permitCorrection(owner: owner, now: now)
        }
    }

    func airPlayHandoffPosition() -> TimeInterval? {
        guard let item = player.currentItem, let owner = airPlayTimelineOwner(item) else { return nil }
        return airPlayVODTimeline.protectedPosition(owner: owner, now: ProcessInfo.processInfo.systemUptime)
    }

    func cancelAirPlayTimelineEpisode() {
        airPlayResumePositionTask?.cancel()
        airPlayResumePositionTask = nil
        airPlayVODTimeline = AirPlayVODTimeline()
    }

    /// Used both by the regular timeline and during verified recovery. A sample
    /// alone is never permission to start playback or seek. For online media we
    /// require that this actual item advertises the target as seekable.
    func airPlayObservedPosition(_ observed: TimeInterval) -> TimeInterval {
        guard let item = player.currentItem, let owner = airPlayTimelineOwner(item) else { return observed }
        let now = ProcessInfo.processInfo.systemUptime
        let anchor = airPlayVODTimeline.protectedPosition(owner: owner, now: now)
        let seekable = anchor.map { seconds in
            let target = CMTime(seconds: seconds, preferredTimescale: 600)
            return item.seekableTimeRanges.contains { $0.timeRangeValue.containsTime(target) }
        } ?? false
        let canCorrect = !route.isClassifyingPause && route.allowsPlayback
            && player.rate > 0 && player.timeControlStatus == .playing
        let sample = airPlayVODTimeline.observe(owner: owner, observed: observed, duration: item.duration.seconds,
            now: now, external: usesAirPlayRoute, playing: canCorrect, anchorSeekable: seekable && route.hasAirPlayAudio)
        if let target = sample.correction {
            breakWatchedContinuity()
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: 0.25, preferredTimescale: 600),
                toleranceAfter: CMTime(seconds: 0.25, preferredTimescale: 600), completionHandler: { _ in })
            route.record("airplay.vod.confirmedRewind", "one position-only seek; receiver advertised range")
        }
        return sample.position
    }

    /// Named for the original offline feature; identity/range checks also work
    /// for a finite, seekable online VOD. Live and unknown duration never qualify.
    func captureResumeAnchor(_ item: AVPlayerItem) -> AirPlayResumeAnchor? {
        guard usesAirPlayRoute, let owner = airPlayTimelineOwner(item) else { return nil }
        noteAirPlayTimelineTransition()
        guard airPlayHandoffPosition() != nil else { return nil }
        return .init(owner: owner, generation: route.generation)
    }

    func verifyResumeAnchor(_ anchor: AirPlayResumeAnchor, item: AVPlayerItem) {
        guard airPlayTimelineOwner(item) == anchor.owner, route.generation == anchor.generation else { return }
        airPlayVODTimeline.permitCorrection(owner: anchor.owner, now: ProcessInfo.processInfo.systemUptime)
        airPlayResumePositionTask?.cancel()
        airPlayResumePositionTask = Task { @MainActor [weak self, weak item] in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(10))
            while clock.now < deadline {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                guard clock.now < deadline, let self, let item, self.usesAirPlayRoute,
                      self.airPlayTimelineOwner(item) == anchor.owner, self.route.generation == anchor.generation,
                      self.route.allowsPlayback, !self.route.isClassifyingPause,
                      self.airPlayHandoffPosition() != nil else { return }
                _ = self.airPlayObservedPosition(item.currentTime().seconds)
            }
        }
    }
}
