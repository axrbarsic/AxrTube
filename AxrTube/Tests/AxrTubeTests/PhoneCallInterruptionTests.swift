import Testing
@testable import AxrTubeCore

/// Звонок, чужой звук и отключённые наушники: когда пауза и когда звук возвращается сам.
@Suite("Прерывания звука")
struct PhoneCallInterruptionTests {
    @Test("State machine pauses/yields on began and resumes exactly once when allowed")
    func stateMachineResumesExactlyOnce() {
        var state = AudioInterruptionStateMachine()

        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        #expect(state.isHandling)
        #expect(state.wasPlaying)
        #expect(state.generation == 1)

        #expect(state.ended(shouldResume: true) == .rebuildGraphAndResume)
        #expect(!state.isHandling)
        #expect(!state.wasPlaying)
        #expect(state.ended(shouldResume: true) == .ignore)
    }

    @Test("State machine remains paused when system does not grant resume")
    func stateMachineHonoursMissingShouldResume() {
        var state = AudioInterruptionStateMachine()

        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        #expect(state.ended(shouldResume: false) == .stayPaused)
        #expect(!state.isHandling)
        #expect(!state.wasPlaying)
    }

    @Test("A deliberate Play recovers when interruption ended is never delivered")
    func manualPlayRecoversMissingEndedNotification() {
        var state = AudioInterruptionStateMachine()

        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        let interruptionGeneration = state.generation
        #expect(state.userRequestedPlay() == .rebuildGraphAndResume)
        #expect(!state.isHandling)
        #expect(!state.wasPlaying)
        #expect(state.generation == interruptionGeneration + 1)
    }

    @Test("Lock and foreground do not invalidate an allowed background recovery")
    func lockLifecyclePreservesGeneration() {
        var state = AudioInterruptionStateMachine()
        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        let generation = state.generation

        #expect(state.enteredBackground(playbackAllowed: true, wasPlaying: false) == .ignore)
        #expect(state.enteredForeground() == .ignore)
        #expect(state.generation == generation)
        #expect(state.isHandling)
    }

    @Test("Now Playing generation rejects stale callbacks from an old saved item")
    func nowPlayingSourceGenerationRejectsStaleOwner() {
        var source = NowPlayingSourceState()
        let first = source.activate(itemKey: "saved-a")
        let second = source.activate(itemKey: "saved-b")

        #expect(!source.accepts(generation: first, itemKey: "saved-a"))
        let staleClearAccepted = source.clear(generation: first)
        #expect(!staleClearAccepted)
        #expect(source.accepts(generation: second, itemKey: "saved-b"))
        let currentClearAccepted = source.clear(generation: second)
        #expect(currentClearAccepted)
        #expect(source.itemKey == nil)
    }

    @Test("State machine does not auto-resume media that was already paused")
    func stateMachinePreservesUserPause() {
        var state = AudioInterruptionStateMachine()

        #expect(state.began(wasPlaying: false) == .pauseAndYield)
        #expect(state.ended(shouldResume: true) == .stayPaused)
    }

    @Test("Duplicate began preserves resume intent and recovery generation")
    func stateMachineIgnoresDuplicateBegan() {
        var state = AudioInterruptionStateMachine()

        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        let generation = state.generation
        #expect(state.began(wasPlaying: false) == .ignore)
        #expect(state.wasPlaying)
        #expect(state.generation == generation)
    }

    @Test("Twenty repeated audio cycles keep one-shot recovery and pause intent")
    func stateMachineSurvivesTwentyMixedCycles() {
        var state = AudioInterruptionStateMachine()

        for cycle in 0..<20 {
            #expect(state.began(wasPlaying: true) == .pauseAndYield)
            #expect(state.began(wasPlaying: false) == .ignore)
            if cycle.isMultiple(of: 2) {
                #expect(state.ended(shouldResume: true) == .rebuildGraphAndResume)
            } else {
                #expect(state.ended(shouldResume: false) == .stayPaused)
            }
            #expect(state.ended(shouldResume: true) == .ignore)

            #expect(state.routeBecameUnavailable() == .pauseAndYield)
            #expect(state.routeBecameAvailable() == .stayPaused)
            #expect(state.mediaServicesLost(wasPlaying: true) == .pauseAndYield)
            #expect(state.mediaServicesReset() == .rebuildGraphAndStayPaused)
            #expect(state.enteredBackground(playbackAllowed: true, wasPlaying: true) == .ignore)
            #expect(state.enteredForeground() == .ignore)
            #expect(!state.isHandling)
            #expect(!state.mediaServicesAreLost)
        }
    }

    @Test("Manual pause during interruption cancels automatic resume")
    func manualPauseWinsDuringInterruption() {
        var state = AudioInterruptionStateMachine()
        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        state.userPaused()
        #expect(state.ended(shouldResume: true) == .stayPaused)
    }

    @Test("Route loss before interruption preserves the real playback intent")
    func routeLossBeforeInterruptionPreservesIntent() {
        var state = AudioInterruptionStateMachine()
        state.playbackBecameActive()

        #expect(state.routeBecameUnavailable(wasPlaying: true) == .pauseAndYield)
        #expect(state.userWantsPlayback)
        #expect(state.sourceBegan(.systemInterruption, wasPlaying: false) == .pauseAndYield)
        let generation = state.generation
        #expect(state.wasPlaying)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: true) == .rebuildGraphAndResume)
        #expect(state.acceptsPendingResume(generation: generation))
        let firstCompletion = state.completePendingResume(generation: generation)
        let duplicateCompletion = state.completePendingResume(generation: generation)
        #expect(firstCompletion)
        #expect(!duplicateCompletion)
    }

    @Test("User pause cancels an already approved pending resume")
    func userPauseCancelsPendingResume() {
        var state = AudioInterruptionStateMachine()
        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        #expect(state.ended(shouldResume: true) == .rebuildGraphAndResume)
        let generation = state.generation
        #expect(state.acceptsPendingResume(generation: generation))

        state.userPaused()

        #expect(!state.userWantsPlayback)
        #expect(!state.pendingSystemResume)
        #expect(!state.acceptsPendingResume(generation: generation))
    }

    @Test("Item reset rejects a stale interruption end")
    func itemResetRejectsStaleEnded() {
        var state = AudioInterruptionStateMachine()
        #expect(state.began(wasPlaying: true) == .pauseAndYield)
        let oldGeneration = state.generation

        state.reset()

        #expect(state.ended(shouldResume: true) == .ignore)
        #expect(!state.acceptsPendingResume(generation: oldGeneration))
        #expect(!state.userWantsPlayback)
    }

    @Test("Route-disconnected interruption never resumes before its causal end")
    func routeDisconnectedWaitsForEnded() {
        var state = AudioInterruptionStateMachine()
        #expect(state.sourceBegan(.systemInterruption, wasPlaying: true) == .pauseAndYield)
        let generation = state.generation
        #expect(state.isHandling)
        #expect(!state.pendingSystemResume)
        #expect(state.generation == generation)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: false) == .rebuildGraphAndResume)
        #expect(state.acceptsPendingResume(generation: generation))
    }

    @Test("Spoken hint cannot resume while a real interruption is still active")
    func overlappingHintEndsBeforeSystemInterruption() {
        var state = AudioInterruptionStateMachine()
        #expect(state.sourceBegan(.secondaryAudioHint, wasPlaying: true) == .pauseAndYield)
        #expect(state.sourceBegan(.systemInterruption, wasPlaying: false) == .ignore)
        #expect(state.sourceEnded(.secondaryAudioHint, shouldResume: true) == .ignore)
        #expect(state.isHandling)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: true) == .rebuildGraphAndResume)
        #expect(!state.isHandling)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: true) == .ignore)
    }

    @Test("Causal system end preserves playback intent when recommendation is absent")
    func causalSystemEndPreservesPlaybackIntent() {
        var state = AudioInterruptionStateMachine()
        #expect(state.sourceBegan(.systemInterruption, wasPlaying: true) == .pauseAndYield)
        #expect(state.sourceBegan(.secondaryAudioHint, wasPlaying: false) == .ignore)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: false) == .ignore)
        #expect(state.sourceEnded(.secondaryAudioHint, shouldResume: true) == .rebuildGraphAndResume)
    }

    @Test("Manual pause wins across overlapping audio sources")
    func manualPauseWinsAcrossOverlappingSources() {
        var state = AudioInterruptionStateMachine()
        #expect(state.sourceBegan(.secondaryAudioHint, wasPlaying: true) == .pauseAndYield)
        #expect(state.sourceBegan(.systemInterruption, wasPlaying: false) == .ignore)
        state.userPaused()
        #expect(state.sourceEnded(.systemInterruption, shouldResume: true) == .ignore)
        #expect(state.sourceEnded(.secondaryAudioHint, shouldResume: true) == .stayPaused)
    }
}
