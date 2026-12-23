/// Pure transition model for system audio interruptions. Keeping policy separate
/// from AVFoundation lets notification sequences be regression-tested on every
/// Swift Package test host while the iOS build verifies the concrete session calls.
public struct AudioInterruptionStateMachine: Sendable {
    public enum Source: Sendable {
        case systemInterruption
        case secondaryAudioHint
    }

    public enum Action: Equatable, Sendable {
        case pauseAndYield
        /// Reactivate the session and resume once. The concrete owner preserves
        /// the item and rebuilds only after a failed post-resume health check.
        case rebuildGraphAndResume
        /// Media services were reset. Rebuild while paused; Apple requires a new
        /// user playback action rather than silently restarting media.
        case rebuildGraphAndStayPaused
        case stayPaused
        case ignore
    }

    public private(set) var isHandling = false
    public private(set) var wasPlaying = false
    /// Durable playback intent is separate from AVPlayer.rate. A route change can
    /// publish rate=0 immediately before the matching interruption notification.
    /// That system pause must not be mistaken for a user pause.
    public private(set) var userWantsPlayback = false
    /// Set only after the final interruption source ends with resume permission.
    /// The owner clears it after one successful session activation or any newer
    /// user, item, route, or media-services transition.
    public private(set) var pendingSystemResume = false
    public private(set) var generation: UInt = 0
    public private(set) var mediaServicesAreLost = false
    public private(set) var wasPlayingBeforeMediaServicesLoss = false
    private var systemInterruptionActive = false
    private var secondaryAudioHintActive = false
    private var secondaryHintReceiver: (port: String, generation: UInt)?
    private var systemParticipatedInCycle = false
    private var systemResumePermission: Bool?
    // Keep interruption context across an unplug event, but don't let a
    // delayed quality/start result play over the newly selected speaker.
    private var routeNeedsExplicitOrSystemResume = false
    /// A TV session must not move to the phone over a route transition. The
    /// optional port UID is used only in memory to recognise the same receiver.
    public private(set) var externalRouteWasLost = false
    private var interruptedExternalPort: String?
    private var lastObservedExternalPort: String?
    private var externalHoldNeedsSystemEnd = false
    /// Set only if iOS granted this interruption's resume *after* the original
    /// receiver was already missing. A later unplug callback for that same
    /// loss is not a new transport intent. Any observed receiver ends the window.
    private var grantedWhileReceiverAbsentGeneration: UInt?
    private var verifiedSeekResumeGeneration: UInt?
    private var hintResumePermission = false

    public init() {}

    /// Every deferred source, quality swap and recovery shares this authority.
    public var allowsAutomaticPlayback: Bool {
        userWantsPlayback && !isHandling && !mediaServicesAreLost
            && !routeNeedsExplicitOrSystemResume && !externalRouteWasLost
    }

    /// Item selection changes intent, not the system's ownership of audio.
    /// A new item selected during a spoken notification waits for its end.
    public mutating func selectedItem() {
        routeNeedsExplicitOrSystemResume = false
        clearExternalRouteHold()
        lastObservedExternalPort = nil
        generation &+= 1
        pendingSystemResume = false
        userWantsPlayback = true
        wasPlaying = isHandling
    }

    public var diagnosticSummary: String {
        "handling=\(isHandling) intent=\(userWantsPlayback) "
            + "wasPlaying=\(wasPlaying) pendingResume=\(pendingSystemResume) "
            + "generation=\(generation)"
    }

    public mutating func began(wasPlaying: Bool) -> Action {
        guard !isHandling else { return .ignore }
        generation &+= 1
        isHandling = true
        pendingSystemResume = false
        if wasPlaying { userWantsPlayback = true }
        self.wasPlaying = wasPlaying || userWantsPlayback
        return .pauseAndYield
    }

    /// Coalesces overlapping AVAudioSession interruption and spoken-prompt hint
    /// notifications into one pause/resume cycle. An end for one source cannot
    /// resume while the other source still owns audio.
    public mutating func sourceBegan(_ source: Source, wasPlaying: Bool, externalPort: String? = nil) -> Action {
        let hadBlocker = systemInterruptionActive || secondaryAudioHintActive
        switch source {
        case .systemInterruption:
            guard !systemInterruptionActive else { return .ignore }
            grantedWhileReceiverAbsentGeneration = nil
            systemInterruptionActive = true
            systemParticipatedInCycle = true
            if externalRouteWasLost { externalHoldNeedsSystemEnd = true }
        case .secondaryAudioHint:
            guard !secondaryAudioHintActive else { return .ignore }
            secondaryAudioHintActive = true
        }
        let action: Action
        if !hadBlocker {
            systemParticipatedInCycle = source == .systemInterruption
            systemResumePermission = nil
            hintResumePermission = false
            action = began(wasPlaying: wasPlaying)
        } else {
            action = .ignore
        }
        if source == .secondaryAudioHint {
            secondaryHintReceiver = externalPort.flatMap { $0.isEmpty ? nil : ($0, generation) }
        }
        return action
    }

    /// A hint end can be missed while the app is in the background (Apple QA1882).
    /// A fresh foreground snapshot can retire only an advisory pause from this
    /// generation and this receiver. Never infer that a real interruption ended.
    public mutating func reconcileAirPlaySecondaryHint(
        stillSilenced: Bool, externalPort: String?
    ) -> Action? {
        guard secondaryAudioHintActive, !mediaServicesAreLost, userWantsPlayback,
              !externalHoldNeedsSystemEnd || systemParticipatedInCycle,
              wasPlaying, let owner = secondaryHintReceiver, owner.generation == generation else { return nil }
        observeExternalOutput(port: externalPort)
        guard !stillSilenced, externalPort == owner.port,
              mayResumeOnOutput(externalPort: owner.port) else { return nil }
        // Bind any later async activation/seek to this receiver as well. A
        // foreground observation is not authorization to start on the speaker.
        noteExternalRouteLoss(port: owner.port)
        return sourceEnded(.secondaryAudioHint, shouldResume: true)
    }

    public mutating func sourceEnded(
        _ source: Source, shouldResume: Bool, externalOutputIsAbsent: Bool = false
    ) -> Action {
        switch source {
        case .systemInterruption:
            guard systemInterruptionActive else { return .ignore }
            systemInterruptionActive = false
            // `shouldResume` is a recommendation, not the notification that the
            // competing audio owner has yielded. ChatGPT voice input can send a
            // causal `.ended` with no option even though this app was playing and
            // the user never paused it. Preserve that explicit user intent and let
            // the concrete owner use `setActive(true)` as the final arbitration
            // gate. A user/AirPods/Siri pause has already cleared the intent.
            systemResumePermission = shouldResume || (userWantsPlayback && !externalRouteWasLost)
            // A secondary-audio hint may outlive the real system interruption.
            // Sample the route at the actual grant, not when the final hint ends.
            let waitingForKnownTV = shouldResume && externalHoldNeedsSystemEnd && externalOutputIsAbsent
                && interruptedExternalPort != nil
                && (lastObservedExternalPort == nil || lastObservedExternalPort == interruptedExternalPort)
            grantedWhileReceiverAbsentGeneration = waitingForKnownTV ? generation : nil
        case .secondaryAudioHint:
            guard secondaryAudioHintActive else { return .ignore }
            secondaryAudioHintActive = false
            secondaryHintReceiver = nil
            hintResumePermission = shouldResume
        }
        guard !systemInterruptionActive, !secondaryAudioHintActive else { return .ignore }
        let permitted = systemParticipatedInCycle
            ? systemResumePermission == true
            : hintResumePermission
        systemParticipatedInCycle = false
        systemResumePermission = nil
        hintResumePermission = false
        let action = ended(shouldResume: permitted)
        if action != .rebuildGraphAndResume { grantedWhileReceiverAbsentGeneration = nil }
        return action
    }

    public mutating func ended(shouldResume: Bool) -> Action {
        guard isHandling else { return .ignore }
        let resume = shouldResume && wasPlaying && userWantsPlayback
        isHandling = false
        wasPlaying = false
        pendingSystemResume = resume
        if resume { routeNeedsExplicitOrSystemResume = false }
        return resume ? .rebuildGraphAndResume : .stayPaused
    }

    /// Records actual playback without creating a new interruption generation.
    /// Initial audio-first playback reaches this point only after a user selected
    /// an item and its first buffer became playable.
    public mutating func playbackBecameActive() {
        guard !isHandling, !mediaServicesAreLost else { return }
        userWantsPlayback = true
    }

    public func acceptsPendingResume(generation: UInt) -> Bool {
        self.generation == generation
            && pendingSystemResume
            && userWantsPlayback
            && !isHandling
            && !mediaServicesAreLost
    }

    @discardableResult
    public mutating func completePendingResume(generation: UInt) -> Bool {
        guard acceptsPendingResume(generation: generation) else { return false }
        pendingSystemResume = false
        return true
    }

    public mutating func cancelPendingResume() {
        pendingSystemResume = false
        generation &+= 1
    }

    public mutating func noteExternalRouteLoss(port: String?) {
        externalRouteWasLost = true
        if interruptedExternalPort == nil { interruptedExternalPort = port ?? lastObservedExternalPort }
        if systemInterruptionActive { externalHoldNeedsSystemEnd = true }
    }

    /// The route callback may already report the speaker by the time the
    /// following interruption arrives. Remember the prior receiver in memory
    /// even if there was only a configuration-change (not an unplug) event.
    public mutating func observeExternalOutput(port: String?) {
        if let port {
            grantedWhileReceiverAbsentGeneration = nil
            if let owner = secondaryHintReceiver, owner.port != port { secondaryHintReceiver = nil }
            if let previous = lastObservedExternalPort, previous != port {
                noteExternalRouteLoss(port: previous)
            }
            if externalRouteWasLost, !externalHoldNeedsSystemEnd, !isHandling, !pendingSystemResume,
               interruptedExternalPort == port {
                clearExternalRouteHold() // route-only flicker; never a Play command
            }
            lastObservedExternalPort = port
        } else if let lastObservedExternalPort {
            noteExternalRouteLoss(port: lastObservedExternalPort)
        }
    }

    public func mayResumeOnOutput(externalPort: String?) -> Bool {
        guard externalRouteWasLost else { return true }
        guard let externalPort, let interruptedExternalPort else { return false }
        return interruptedExternalPort == externalPort
    }

    /// Only a real system end and a proven external route may release this
    /// hold automatically. Explicit local Play/selection are handled separately.
    public mutating func authorizePendingResume(generation: UInt, externalPort: String?) -> Bool {
        guard acceptsPendingResume(generation: generation),
              mayResumeOnOutput(externalPort: externalPort) else { return false }
        clearExternalRouteHold()
        return true
    }

    public var pendingResumeAwaitsSeek: Bool {
        verifiedSeekResumeGeneration == generation && pendingSystemResume
    }

    public mutating func setResumeAwaitingSeek(_ waiting: Bool, generation: UInt) {
        guard self.generation == generation else { return }
        verifiedSeekResumeGeneration = waiting ? generation : nil
    }

    private mutating func clearExternalRouteHold() {
        grantedWhileReceiverAbsentGeneration = nil
        externalRouteWasLost = false
        interruptedExternalPort = nil
        externalHoldNeedsSystemEnd = false
    }

    /// Recovers from an interruption whose matching `.ended` notification was
    /// never delivered. Apple documents that begin/end notifications are not a
    /// guaranteed pair. A deliberate Play from the user is therefore allowed to
    /// take ownership again after the competing audio app has yielded, while a
    /// media-services outage remains non-recoverable until reset arrives.
    public mutating func userRequestedPlay() -> Action {
        guard !mediaServicesAreLost else { return .stayPaused }
        clearAudioSources()
        generation &+= 1
        isHandling = false
        wasPlaying = false
        userWantsPlayback = true
        pendingSystemResume = false
        return .rebuildGraphAndResume
    }

    /// A user or Siri pause received during an interruption wins over the
    /// pre-interruption resume intent. It also invalidates any in-flight seek or
    /// graph rebuild completion from an older generation.
    public mutating func userPaused() {
        generation &+= 1
        wasPlaying = false
        userWantsPlayback = false
        pendingSystemResume = false
        wasPlayingBeforeMediaServicesLoss = false
    }

    public mutating func routeBecameUnavailable(
        wasPlaying: Bool = false, previousExternalPort: String? = nil, currentExternalPort: String? = nil
    ) -> Action {
        if let previousExternalPort, !previousExternalPort.isEmpty,
           currentExternalPort == nil, interruptedExternalPort == previousExternalPort,
           grantedWhileReceiverAbsentGeneration == generation, !pendingResumeAwaitsSeek,
           acceptsPendingResume(generation: generation) {
            // The transport still stays paused. Keep only the prior permission
            // to resume on the original TV, not on this or any other output.
            return .stayPaused
        }
        grantedWhileReceiverAbsentGeneration = nil
        routeNeedsExplicitOrSystemResume = true
        generation &+= 1
        self.wasPlaying = false
        pendingSystemResume = false
        if wasPlaying { userWantsPlayback = true }
        return .pauseAndYield
    }

    public mutating func routeBecameAvailable() -> Action {
        guard !isHandling, !pendingSystemResume else { return .stayPaused }
        generation &+= 1
        return .stayPaused
    }

    public mutating func mediaServicesLost(wasPlaying: Bool) -> Action {
        generation &+= 1
        mediaServicesAreLost = true
        wasPlayingBeforeMediaServicesLoss = wasPlaying
        self.wasPlaying = false
        pendingSystemResume = false
        return .pauseAndYield
    }

    public mutating func mediaServicesReset() -> Action {
        generation &+= 1
        guard mediaServicesAreLost else { return .stayPaused }
        mediaServicesAreLost = false
        wasPlayingBeforeMediaServicesLoss = false
        userWantsPlayback = false
        pendingSystemResume = false
        return .rebuildGraphAndStayPaused
    }

    public mutating func enteredBackground(
        playbackAllowed: Bool,
        wasPlaying: Bool
    ) -> Action {
        guard !playbackAllowed, wasPlaying || userWantsPlayback else { return .ignore }
        generation &+= 1
        self.wasPlaying = false
        userWantsPlayback = false
        pendingSystemResume = false
        return .stayPaused
    }

    public mutating func enteredForeground() -> Action {
        return .ignore
    }

    public mutating func invalidatePendingRecovery() {
        generation &+= 1
        pendingSystemResume = false
    }

    public mutating func reset() {
        generation &+= 1
        isHandling = false
        wasPlaying = false
        userWantsPlayback = false
        pendingSystemResume = false
        mediaServicesAreLost = false
        wasPlayingBeforeMediaServicesLoss = false
        clearAudioSources()
    }

    private mutating func clearAudioSources() {
        routeNeedsExplicitOrSystemResume = false
        clearExternalRouteHold()
        lastObservedExternalPort = nil
        systemInterruptionActive = false
        secondaryAudioHintActive = false
        secondaryHintReceiver = nil
        systemParticipatedInCycle = false
        systemResumePermission = nil
        hintResumePermission = false
    }
}
