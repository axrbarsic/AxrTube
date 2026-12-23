import Foundation
import Testing
@testable import AxrTube

struct AirPlayReturnCoordinatorTests {
    private func mayReturn(_ state: AirPlayReturnCoordinator, external: Bool = false, interrupted: Bool = false,
                           video: String = "fixture", generation: UInt = 7, audioOnly: Bool = true) -> Bool {
        state.shouldReturnToLocal(videoID: video, generation: generation, audioOnly: audioOnly,
                                  external: external, interrupted: interrupted)
    }

    @Test func receiverAudioDropsBeforeExternalVideoAndReturnsWithoutAnyRebuild() {
        var state = AirPlayReturnCoordinator()
        // An audio-only choice may be waiting for a voluntary return. A route
        // observation, even a stable one, does not count as local Play.
        state.rememberLocalAudioOnly(true, videoID: "fixture", generation: 7)
        #expect(!mayReturn(state, external: true))                       // TV playing
        state.suspendLocalIntent()
        #expect(!mayReturn(state, external: true, interrupted: true))    // speaker audio, external video still true
        #expect(!mayReturn(state, external: false, interrupted: true))   // external video falls ~141ms later
        #expect(!mayReturn(state))                                      // ready callbacks, no explicit local Play
        #expect(!mayReturn(state, external: true))                       // same TV reselected
        #expect(state.transition == nil)
        state.userChosePhone(videoID: "fixture", generation: 7)
        #expect(mayReturn(state))
        #expect(!mayReturn(state, interrupted: true))
    }

    @Test func localPlayWithoutAnOutstandingModeChangeKeepsWorkingHTTPS() {
        var state = AirPlayReturnCoordinator()
        state.userChosePhone(videoID: "fixture", generation: 7)
        #expect(!mayReturn(state, audioOnly: false))
        #expect(!mayReturn(state))
    }

    @Test func onlyAPreviouslyLostMatchingReceiverAndVideoCanConfirmReturn() {
        var state = AirPlayReturnCoordinator()
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: "fixture-TV") == .unchanged)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: nil) == .dropped)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: "") == .unchanged)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: "other-TV") == .unchanged)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: nil) == .dropped)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: "other-TV") == .sameReceiverReturned)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: "other-TV") == .unchanged)
        #expect(state.observeReceiver(videoID: "fixture", generation: 7, port: nil) == .dropped)
        #expect(state.observeReceiver(videoID: "next", generation: 8, port: "other-TV") == .unchanged)
    }

    @Test func explicitModeChangeDoesNotCrossItemsOrGenerationsAndTapsCoalesce() {
        var state = AirPlayReturnCoordinator()
        state.requestMode(videoID: "fixture", generation: 7, from: false, to: true, onPhone: true)
        #expect(mayReturn(state))
        #expect(!mayReturn(state, video: "next"))
        #expect(!mayReturn(state, generation: 8))
        state.requestMode(videoID: "fixture", generation: 7, from: true, to: false, onPhone: true)
        #expect(!mayReturn(state, audioOnly: false))
        state.userChosePhone(videoID: "fixture", generation: 7)
        #expect(!mayReturn(state, audioOnly: false))
    }

    @Test func cancelledReturnAndLateCompletionCannotAffectReplacement() {
        var state = AirPlayReturnCoordinator()
        state.requestMode(videoID: "fixture", generation: 7, from: false, to: true, onPhone: true)
        let first = UUID(), next = UUID()
        state.begin(first)
        state.suspendLocalIntent()
        state.finish(first, installedMode: nil)
        #expect(!mayReturn(state))
        state.userChosePhone(videoID: "fixture", generation: 7)
        state.begin(next)
        state.finish(first, installedMode: true)
        #expect(state.transition == next)
        #expect(mayReturn(state))
        state.finish(next, installedMode: true)
        #expect(!mayReturn(state))
        #expect(state.transition == nil)
        state.reset()
        #expect(!mayReturn(state, generation: 8))
    }

    @Test func zeroFromOldItemCannotWipePositionButNewerExplicitSeekWins() {
        func position(_ observed: Double, pending: Double? = nil, trusted: Double? = nil, newSeek: Bool = false) -> Double? {
            AirPlayReturnCoordinator.handoffPosition(pending: pending, trusted: trusted,
                captured: 720, observed: observed, newSeek: newSeek)
        }
        #expect(position(0) == 720)
        #expect(position(1.2) == 720)
        #expect(position(12) == 720)
        #expect(position(.nan) == 720)
        #expect(position(722) == 722)
        #expect(position(0.2, trusted: 730) == 730)
        #expect(position(0.2, pending: 0, trusted: 730) == 0)
        #expect(position(0, newSeek: true) == 0)
        #expect(position(41, newSeek: true) == 41)
        #expect(position(.nan, newSeek: true) == nil)
    }
}
