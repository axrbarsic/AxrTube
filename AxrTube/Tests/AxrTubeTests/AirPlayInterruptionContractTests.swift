import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("AirPlay interruption and output ownership")
struct AirPlayInterruptionContractTests {
    @Test func configChangeToSpeakerBeforeBeganKeepsPriorReceiverPrivateAndBound() {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        state.observeExternalOutput(port: "last-TV")
        state.observeExternalOutput(port: nil)
        #expect(!state.allowsAutomaticPlayback)
        _ = state.sourceBegan(.systemInterruption, wasPlaying: false)
        _ = state.sourceEnded(.systemInterruption, shouldResume: true)
        let speakerWasAuthorized = state.authorizePendingResume(generation: state.generation, externalPort: nil)
        #expect(!speakerWasAuthorized)
        let otherTVWasAuthorized = state.authorizePendingResume(generation: state.generation, externalPort: "other-TV")
        #expect(!otherTVWasAuthorized)
        let sameTVWasAuthorized = state.authorizePendingResume(generation: state.generation, externalPort: "last-TV")
        #expect(sameTVWasAuthorized)

        state.selectedItem()
        state.noteExternalRouteLoss(port: nil)
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true)
        _ = state.sourceEnded(.systemInterruption, shouldResume: true)
        let unknownTVWasAuthorized = state.authorizePendingResume(generation: state.generation, externalPort: "unidentified-TV")
        #expect(!unknownTVWasAuthorized)
    }

    @Test func realEndCannotMoveTVAudioToSpeakerOrAnotherReceiver() {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true)
        state.noteExternalRouteLoss(port: "tv-A")
        // No later system callback may replace the interrupted receiver's identity.
        state.noteExternalRouteLoss(port: "tv-B")
        #expect(state.sourceEnded(.systemInterruption, shouldResume: true) == .rebuildGraphAndResume)
        let generation = state.generation
        let speakerMayRestart = state.authorizePendingResume(generation: generation, externalPort: nil)
        #expect(!speakerMayRestart)
        let otherTVMayRestart = state.authorizePendingResume(generation: generation, externalPort: "tv-B")
        #expect(!otherTVMayRestart)
        #expect(!state.allowsAutomaticPlayback)
        #expect(state.pendingSystemResume)
        let sameTVMayRestart = state.authorizePendingResume(generation: generation, externalPort: "tv-A")
        #expect(sameTVMayRestart)
        #expect(state.allowsAutomaticPlayback)
        let didComplete = state.completePendingResume(generation: generation)
        #expect(didComplete)
        let completedTwice = state.completePendingResume(generation: generation)
        #expect(!completedTwice)
    }

    @Test func externalSystemDeclineAndUserPauseRemainAuthoritative() {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true)
        state.noteExternalRouteLoss(port: nil)
        #expect(state.sourceEnded(.systemInterruption, shouldResume: false) == .stayPaused)
        let deniedEndRestarted = state.authorizePendingResume(generation: state.generation, externalPort: "tv")
        #expect(!deniedEndRestarted)
        #expect(!state.allowsAutomaticPlayback)
        _ = state.userRequestedPlay()
        #expect(state.allowsAutomaticPlayback)
        _ = state.sourceBegan(.systemInterruption, wasPlaying: true)
        state.noteExternalRouteLoss(port: "tv")
        _ = state.sourceEnded(.systemInterruption, shouldResume: true)
        let old = state.generation
        state.userPaused()
        let staleEndRestarted = state.authorizePendingResume(generation: old, externalPort: "tv")
        #expect(!staleEndRestarted)
    }
}
