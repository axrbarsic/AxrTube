import Foundation
import Testing
@testable import AxrTube

@Suite("AirPlay VOD transition timeline")
struct AirPlayVODTimelineTests {
    private struct OtherItem {}
    private let a = AirPlayVODTimeline.Owner(video: "a", item: ObjectIdentifier(String.self), playback: 1, seek: 0)
    private let duration = 900.0

    private func sample(_ state: inout AirPlayVODTimeline, _ observed: Double, _ now: Double,
                        owner: AirPlayVODTimeline.Owner? = nil, external: Bool = true,
                        playing: Bool = true, range: Bool = true) -> AirPlayVODTimeline.Sample {
        state.observe(owner: owner ?? a, observed: observed, duration: duration, now: now,
                      external: external, playing: playing, anchorSeekable: range)
    }

    @Test func warmVODProtectsAdvancingNearZeroAndIssuesOnlyOneRangeCheckedSeek() {
        var state = AirPlayVODTimeline()
        #expect(sample(&state, 412, 0).position == 412)
        // An early origin tick before notification may update the UI but must
        // not become the trusted handoff position when the transition arrives.
        #expect(sample(&state, 0.25, 0.1) == .init(position: 0.25))
        #expect(state.begin(owner: a, observed: 0.25, duration: duration, now: 0.2) == 412)
        state.permitCorrection(owner: a, now: 0.21)
        #expect(sample(&state, 0, 0.3) == .init(position: 412))
        #expect(sample(&state, 0.2, 0.5, range: false) == .init(position: 412))
        #expect(sample(&state, 1.01, 1.1) == .init(position: 412, correction: 412))
        #expect(sample(&state, 1.25, 1.3) == .init(position: 412))
        #expect(sample(&state, 412.2, 1.7) == .init(position: 412.2))
        #expect(state.protectedPosition(owner: a, now: 2) == nil)
    }

    @Test func oneLateLowSampleAndSmallNormalLagNeverCauseASeek() {
        var state = AirPlayVODTimeline()
        _ = state.begin(owner: a, observed: 412, duration: duration, now: 0)
        state.permitCorrection(owner: a, now: 0)
        #expect(sample(&state, 1.25, 1.5) == .init(position: 412))
        #expect(sample(&state, 411.6, 1.8) == .init(position: 411.6))
        #expect(sample(&state, 412.3, 2) == .init(position: 412.3))
    }

    @Test func pauseRouteLossAndSceneEventAloneCannotIssueASeek() {
        var state = AirPlayVODTimeline()
        _ = state.begin(owner: a, observed: 412, duration: duration, now: 0)
        #expect(sample(&state, 0, 0.1) == .init(position: 412))
        #expect(sample(&state, 0.3, 0.3) == .init(position: 412))
        state.permitCorrection(owner: a, now: 0.4)
        #expect(sample(&state, 0.4, 0.4, playing: false) == .init(position: 412))
        #expect(sample(&state, 0.6, 0.6, external: false) == .init(position: 412))
        #expect(sample(&state, 0.9, 0.9, range: false) == .init(position: 412))
    }

    @Test func explicitSeekIncludingZeroChangesOwnerAndNeverRestoresOldPosition() {
        var state = AirPlayVODTimeline()
        _ = state.begin(owner: a, observed: 412, duration: duration, now: 0)
        state.permitCorrection(owner: a, now: 0)
        let userSeek = AirPlayVODTimeline.Owner(video: a.video, item: a.item, playback: a.playback, seek: 1)
        #expect(sample(&state, 0, 0.1, owner: userSeek) == .init(position: 0))
        #expect(sample(&state, 0.2, 0.2, owner: userSeek) == .init(position: 0.2))
        #expect(state.protectedPosition(owner: userSeek, now: 0.2) == nil)
    }

    @Test func newSelectionReplacedItemAndExplicitReplayDoNotInheritClock() {
        let others = [
            AirPlayVODTimeline.Owner(video: "b", item: a.item, playback: a.playback, seek: a.seek),
            .init(video: a.video, item: ObjectIdentifier(OtherItem.self), playback: a.playback, seek: a.seek),
            .init(video: a.video, item: a.item, playback: a.playback + 1, seek: a.seek)
        ]
        for newOwner in others {
            var state = AirPlayVODTimeline()
            _ = state.begin(owner: a, observed: 412, duration: duration, now: 0)
            state.permitCorrection(owner: a, now: 0)
            #expect(sample(&state, 0, 0.1, owner: newOwner) == .init(position: 0))
            #expect(state.protectedPosition(owner: newOwner, now: 0.2) == nil)
        }
    }

    @Test func boundedRecoveryCannotFreezeUIAndReorderedNotificationsDoNotExtendWindow() {
        var state = AirPlayVODTimeline()
        _ = state.begin(owner: a, observed: 412, duration: duration, now: 0)
        #expect(sample(&state, 0, 0.2, playing: false).position == 412)
        _ = state.begin(owner: a, observed: 0.3, duration: duration, now: 9)
        #expect(sample(&state, 0.3, 10.01) == .init(position: 0.3))
        #expect(state.begin(owner: a, observed: 0.5, duration: duration, now: 10.2) == nil)
    }

    @Test func unknownDurationNearEndAndRealUnrelatedNavigationAreLeftAlone() {
        var state = AirPlayVODTimeline()
        #expect(!AirPlayVODTimeline.supportsVOD(isLive: true, duration: 900)) // A DVR window is finite, but it is live.
        #expect(!AirPlayVODTimeline.supportsVOD(isLive: false, duration: .infinity))
        #expect(AirPlayVODTimeline.supportsVOD(isLive: false, duration: 900))
        #expect(state.begin(owner: a, observed: 412, duration: .nan, now: 0) == nil)
        #expect(state.begin(owner: a, observed: 412, duration: .infinity, now: 0) == nil)
        #expect(state.begin(owner: a, observed: 412, duration: 413, now: 0) == nil)
        _ = state.begin(owner: a, observed: 412, duration: duration, now: 0)
        #expect(sample(&state, 223, 0.2) == .init(position: 223))
        #expect(state.protectedPosition(owner: a, now: 0.3) == nil)
        #expect(sample(&state, 5, 0.4) == .init(position: 5))
    }
}
