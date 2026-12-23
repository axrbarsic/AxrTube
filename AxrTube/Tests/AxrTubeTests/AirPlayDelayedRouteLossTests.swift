import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Delayed AirPlay route loss after microphone interruption")
struct AirPlayDelayedRouteLossTests {
    private func interrupted(_ identifiable: Bool = true) -> AudioInterruptionStateMachine {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        state.observeExternalOutput(port: identifiable ? "tv-a" : nil)
        state.noteExternalRouteLoss(port: identifiable ? "tv-a" : nil)
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true)
        return state
    }

    private func endWhileAway(_ state: inout AudioInterruptionStateMachine, granted: Bool = true) {
        state.observeExternalOutput(port: nil)
        _ = state.sourceEnded(.systemInterruption, shouldResume: granted, externalOutputIsAbsent: true)
    }

    @Test func lateUnplugForAlreadyAbsentTVPreservesOnlyItsSingleGrant() {
        var state = interrupted()
        endWhileAway(&state)
        let grant = state.generation
        for _ in 0..<2 {
            #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .stayPaused)
            #expect(state.generation == grant && state.pendingSystemResume)
            #expect(!state.allowsAutomaticPlayback)
            let speaker = state.authorizePendingResume(generation: grant, externalPort: nil)
            let differentTV = state.authorizePendingResume(generation: grant, externalPort: "tv-b")
            #expect(!speaker && !differentTV)
        }
        state.observeExternalOutput(port: "tv-a")
        let sameTV = state.authorizePendingResume(generation: grant, externalPort: "tv-a")
        let first = state.completePendingResume(generation: grant)
        let duplicate = state.completePendingResume(generation: grant)
        #expect(sameTV && first && !duplicate)
    }

    @Test(arguments: [nil, "tv-b", ""])
    func unknownOrDifferentFormerOutputIsNotTheSameLoss(previous: String?) {
        var state = interrupted()
        endWhileAway(&state)
        #expect(state.routeBecameUnavailable(previousExternalPort: previous) == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test(arguments: ["tv-a", "tv-b"])
    func freshLossAfterAnyObservedReceiverInvalidatesOldGrant(returned: String) {
        var state = interrupted()
        endWhileAway(&state)
        state.observeExternalOutput(port: returned)
        state.observeExternalOutput(port: nil)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test(arguments: ["tv-a", "tv-b"])
    func nonemptyCurrentOutputCannotQualifyAsAlreadyAbsent(current: String) {
        var state = interrupted()
        endWhileAway(&state)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a", currentExternalPort: current) == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test func lossAfterEndOnPresentTVIsNew() {
        var state = interrupted()
        _ = state.sourceEnded(.systemInterruption, shouldResume: true, externalOutputIsAbsent: false)
        state.observeExternalOutput(port: nil)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test(arguments: [false, true])
    func overlappingHintCannotCreateOrEraseOriginalRouteEvidence(absentAtSystemEnd: Bool) {
        var state = interrupted()
        _ = state.sourceBegan(.secondaryAudioHint, wasPlaying: false)
        if absentAtSystemEnd { state.observeExternalOutput(port: nil) }
        #expect(state.sourceEnded(.systemInterruption, shouldResume: true,
                                  externalOutputIsAbsent: absentAtSystemEnd) == .ignore)
        state.observeExternalOutput(port: nil)
        _ = state.sourceEnded(.secondaryAudioHint, shouldResume: true, externalOutputIsAbsent: true)
        let delayed = state.routeBecameUnavailable(previousExternalPort: "tv-a")
        #expect(delayed == (absentAtSystemEnd ? .stayPaused : .pauseAndYield))
        #expect(state.pendingSystemResume == absentAtSystemEnd)
    }

    @Test func receiverReturningBetweenTwoEndNotificationsClosesTheDuplicateWindow() {
        var state = interrupted()
        _ = state.sourceBegan(.secondaryAudioHint, wasPlaying: false)
        endWhileAway(&state)
        state.observeExternalOutput(port: "tv-a")
        state.observeExternalOutput(port: nil)
        _ = state.sourceEnded(.secondaryAudioHint, shouldResume: true, externalOutputIsAbsent: true)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test func absentEndDeclinedEndAndSubsequentHintCannotCreateSystemGrant() {
        var state = interrupted()
        state.observeExternalOutput(port: nil)
        #expect(!state.pendingSystemResume)
        endWhileAway(&state, granted: false)
        #expect(!state.pendingSystemResume)
        _ = state.sourceBegan(.secondaryAudioHint, wasPlaying: true)
        _ = state.sourceEnded(.secondaryAudioHint, shouldResume: true, externalOutputIsAbsent: true)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test func unknownInterruptedReceiverDoesNotMatchLaterIdentity() {
        var state = interrupted(false)
        endWhileAway(&state)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        #expect(!state.pendingSystemResume)
    }

    @Test(arguments: [false, true])
    func manualPauseOrNewItemWins(newItem: Bool) {
        var state = interrupted()
        endWhileAway(&state)
        let issued = state.generation
        if newItem { state.selectedItem() } else { state.userPaused() }
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        let oldGrant = state.authorizePendingResume(generation: issued, externalPort: "tv-a")
        #expect(!oldGrant)
    }

    @Test func lossDuringDeferredSeekInvalidatesItsOldStart() {
        var state = interrupted()
        endWhileAway(&state)
        let issued = state.generation
        state.setResumeAwaitingSeek(true, generation: issued)
        #expect(state.routeBecameUnavailable(previousExternalPort: "tv-a") == .pauseAndYield)
        #expect(!state.acceptsPendingResume(generation: issued))
    }
}
