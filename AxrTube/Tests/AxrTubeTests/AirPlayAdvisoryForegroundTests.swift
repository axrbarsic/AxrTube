import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("AirPlay secondary hint when AXR returns to the foreground")
struct AirPlayAdvisoryForegroundTests {
    private func hinted(_ port: String? = "tv-a") -> AudioInterruptionStateMachine {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        state.observeExternalOutput(port: port)
        _ = state.sourceBegan(.secondaryAudioHint, wasPlaying: true, externalPort: port)
        return state
    }

    @Test func clearedHintOnOriginalReceiverCanResumeOnceButNotReroute() {
        var state = hinted()
        let action = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(action == .rebuildGraphAndResume)
        let duplicateForeground = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(duplicateForeground == nil)
        #expect(state.sourceEnded(.secondaryAudioHint, shouldResume: true) == .ignore)
        #expect(!state.isHandling && state.pendingSystemResume)
        let grant = state.generation
        // The audio route is sampled again during activation, before the
        // actual start. Observing a TV must not drop the pending output gate.
        state.observeExternalOutput(port: "tv-a")
        #expect(!state.allowsAutomaticPlayback)
        let speaker = state.authorizePendingResume(generation: grant, externalPort: nil)
        let different = state.authorizePendingResume(generation: grant, externalPort: "tv-b")
        let original = state.authorizePendingResume(generation: grant, externalPort: "tv-a")
        let first = state.completePendingResume(generation: grant)
        let duplicate = state.completePendingResume(generation: grant)
        #expect(!speaker && !different && original && first && !duplicate)
    }

    @Test func stillActiveLiveHintRemainsPaused() {
        var state = hinted()
        let action = state.reconcileAirPlaySecondaryHint(stillSilenced: true, externalPort: "tv-a")
        #expect(action == nil && state.isHandling && !state.pendingSystemResume)
    }

    @Test(arguments: [nil, "tv-b"])
    func missingOrDifferentReceiverCannotStart(current: String?) {
        var state = hinted()
        let action = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: current)
        #expect(action == nil && state.isHandling && !state.allowsAutomaticPlayback)
        if current != nil {
            let switchedBack = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
            #expect(switchedBack == nil)
        }
    }

    @Test(arguments: [nil, ""])
    func unknownOriginDoesNotMatchAnyCurrentTV(origin: String?) {
        var state = hinted(origin)
        let action = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(action == nil && !state.pendingSystemResume)
    }

    @Test(arguments: ["manual-pause", "different-item", "media-services-loss"])
    func newerIntentCannotBeUndone(interveningEvent: String) {
        var state = hinted()
        switch interveningEvent {
        case "manual-pause": state.userPaused()
        case "different-item": state.selectedItem()
        default: _ = state.mediaServicesLost(wasPlaying: true)
        }
        let action = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(action == nil && !state.pendingSystemResume)
    }

    @Test(arguments: [false, true], [false, true])
    func genuineSystemEndOwnsPermission(systemEndsFirst: Bool, granted: Bool) {
        var state = hinted()
        state.noteExternalRouteLoss(port: "tv-a")
        _ = state.sourceBegan(.systemInterruption, wasPlaying: false)
        let result: AudioInterruptionStateMachine.Action?
        if systemEndsFirst {
            #expect(state.sourceEnded(.systemInterruption, shouldResume: granted) == .ignore)
            result = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        } else {
            let advisory = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
            #expect(advisory == .ignore)
            #expect(state.isHandling && !state.pendingSystemResume)
            result = state.sourceEnded(.systemInterruption, shouldResume: granted)
        }
        #expect(result == (granted ? .rebuildGraphAndResume : .stayPaused))
        #expect(state.pendingSystemResume == granted)
        #expect(!state.mayResumeOnOutput(externalPort: nil))
    }

    @Test func systemOnlyOrAlreadyEndedHintIsNeverConsumedByForeground() {
        var systemOnly = AudioInterruptionStateMachine()
        systemOnly.selectedItem()
        _ = systemOnly.sourceBegan(.systemInterruption, wasPlaying: true, externalPort: "tv-a")
        let unchanged = systemOnly.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(unchanged == nil && systemOnly.isHandling)
        var completed = hinted()
        _ = completed.sourceEnded(.secondaryAudioHint, shouldResume: true)
        let duplicate = completed.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(duplicate == nil)
    }

    @Test func separateHintAfterAnEarlierSystemDenialCannotOverrideIt() {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        state.observeExternalOutput(port: "tv-a")
        state.noteExternalRouteLoss(port: "tv-a")
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true, externalPort: "tv-a")
        #expect(state.sourceEnded(.systemInterruption, shouldResume: false) == .stayPaused)
        _ = state.sourceBegan(.secondaryAudioHint, wasPlaying: false, externalPort: "tv-a")
        let action = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(action == nil && !state.pendingSystemResume && !state.allowsAutomaticPlayback)
    }

    @Test func laterAdvisoryCannotFinishSystemThatStartedFirst() {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        state.observeExternalOutput(port: "tv-a")
        state.noteExternalRouteLoss(port: "tv-a")
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true, externalPort: "tv-a")
        _ = state.sourceBegan(.secondaryAudioHint, wasPlaying: false, externalPort: "tv-a")
        let result = state.reconcileAirPlaySecondaryHint(stillSilenced: false, externalPort: "tv-a")
        #expect(result == .ignore && state.isHandling && !state.pendingSystemResume)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: false) == .stayPaused)
        #expect(!state.allowsAutomaticPlayback)
    }
}
