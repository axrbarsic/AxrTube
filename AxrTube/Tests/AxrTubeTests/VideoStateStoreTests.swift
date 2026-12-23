import Foundation
import Testing
@testable import AxrTubeCore

@Suite("Место просмотра")
struct VideoStateStoreTests {
    private func makeStore() -> VideoStateStore { VideoStateStore(suiteName: "place-\(UUID().uuidString)") }

    @Test(arguments: [
        (0.5, 100.0, nil, false), (4, 100, 4, false), (80, 100, 80, false), (96, 100, 96, true),
    ] as [(Double, Double, Double?, Bool)])
    func placeIsKept(position: Double, duration: Double, expected: Double?, completed: Bool) async {
        let store = makeStore()
        await store.save(videoId: "a", position: position, duration: duration)
        let state = await store.state(for: "a")
        #expect(state?.position == expected && (state?.isCompleted ?? false) == completed)
        #expect(state.map { abs($0.watchedFraction - position / duration) < 0.001 } ?? true)
        let start = await store.restoredPosition(for: "a", actualDuration: duration)
        #expect(start == (completed ? 0 : expected ?? 0))
    }

    @Test func videosDoNotShareAPlaceAndCanBeForgotten() async {
        let store = makeStore()
        await store.save(videoId: "a", position: 30, duration: 100)
        await store.save(videoId: "b", position: 60, duration: 200)
        await store.save(videoId: "c", position: 10, duration: 0)
        await store.clear(videoId: "a")
        await store.clear(videoId: "unknown")
        #expect(await store.state(for: "a") == nil)
        #expect(await store.state(for: "b")?.position == 60)
    }

    @Test("Passive route samples cannot erase a saved position, but an explicit reset can")
    func passiveRouteCheckpointPreservesPosition() async {
        let store = makeStore()
        let id = "routePlayback"
        await store.save(videoId: id, position: 42, duration: 100)
        for unstable in [0.0, 0.6, -1.0, .nan] {
            await store.savePassiveCheckpoint(videoId: id, position: unstable, duration: 100)
            #expect(await store.state(for: id)?.position == 42)
        }
        await store.savePassiveCheckpoint(videoId: id, position: 41, duration: 0.7)
        #expect(await store.state(for: id)?.position == 42)
        await store.savePassiveCheckpoint(videoId: id, position: 44, duration: 100)
        #expect(await store.state(for: id)?.position == 44)
        await store.save(videoId: id, position: 0, duration: 100)
        #expect(await store.state(for: id) == nil)
    }

    @Test("Restore clamps a stale position to actual duration")
    func restoreClampsToDuration() async {
        let state = VideoStateStore.State(position: 90, watchedFraction: 0.45, duration: 200)
        #expect(PlaybackPositionPolicy.restoredPosition(state: state, actualDuration: 60) == 59.5)
    }

    @Test("Lifecycle zero does not reset an established playback position")
    func lifecycleZeroDoesNotResetPosition() {
        #expect(PlaybackPositionPolicy.reconciledObservedPosition(
            observed: 0,
            current: 412.5
        ) == 412.5)
    }

    @Test("A real observed position synchronizes the UI clock")
    func realObservedPositionSynchronizes() {
        #expect(PlaybackPositionPolicy.reconciledObservedPosition(
            observed: 413.25,
            current: 0
        ) == 413.25)
    }

    @Test("Explicit seek to start remains accepted after local value is committed")
    func explicitSeekToStartRemainsAccepted() {
        #expect(PlaybackPositionPolicy.reconciledObservedPosition(
            observed: 0,
            current: 0
        ) == 0)
    }
}

@Suite("Waveform interaction arbitration")
struct WaveformInteractionPolicyTests {
    @Test("Horizontal waveform gesture owns seek")
    func horizontalSeek() {
        #expect(WaveformGesturePolicy.intent(horizontal: 30, vertical: 4) == .seek)
    }

    @Test("Vertical waveform gesture remains list scrolling")
    func verticalScroll() {
        #expect(WaveformGesturePolicy.intent(horizontal: 4, vertical: 30) == .scroll)
    }

    @Test("Small movement does not claim either gesture")
    func threshold() {
        #expect(WaveformGesturePolicy.intent(horizontal: 3, vertical: 2) == .undecided)
    }

    @Test("Analysis prioritizes a short range around playback")
    func rangeFirstWindow() {
        let window = LiveAudioScopePolicy.analysisWindow(around: 600, assetDuration: 1_200)
        #expect(window.duration == 3)
        #expect(window.start == 598.5)
    }

    @Test("Dynamic normalization preserves silence and reveals signal")
    func dynamicNormalization() {
        let values = LiveAudioScopePolicy.normalize(
            [0, 0.0005, 0.01, 0.04, 0.012],
            peaks: [0, 0.0008, 0.02, 0.08, 0.018]
        )
        #expect(values[0] == 0)
        #expect(values[1] == 0)
        #expect(values[3] > values[2])
        #expect(values[3] > 0.45)
    }

    @Test("Pause freezes the already visible scope")
    func pauseFreezesScope() {
        #expect(LiveAudioScopePolicy.displaySamples(current: [0.3, 0.7], incoming: [0.9, 0.1], isPlaying: false) == [0.3, 0.7])
        #expect(LiveAudioScopePolicy.displaySamples(current: [0.3, 0.7], incoming: [0.9, 0.1], isPlaying: true) == [0.9, 0.1])
    }

    @Test("Seeking selects a new analysis bucket")
    func seekSelectsNewWindow() {
        #expect(LiveAudioScopePolicy.bucket(for: 42.2) != LiveAudioScopePolicy.bucket(for: 812.4))
        #expect(LiveAudioScopePolicy.analysisWindow(around: 812.4, assetDuration: 1_000).start > 800)
    }

    @Test("Progressive scope becomes real without a completed file")
    func progressiveScopeTransition() {
        let identity = AudioScopeRenderIdentity(videoID: "video", generation: 1)
        var state = ProgressiveAudioScopeState()
        state.accept(identity: identity, samples: [])
        #expect(state.phase == .preparing)

        state.accept(identity: identity, samples: [0.1, 0.7, 0.3])
        #expect(state.phase == .realEnvelope)
        #expect(state.samples == [0.1, 0.7, 0.3])
    }

    @Test("Range progress does not recreate the active scope identity")
    func progressiveScopeIdentityContinuity() {
        let identity = AudioScopeRenderIdentity(videoID: "video", generation: 7)
        var state = ProgressiveAudioScopeState()
        state.accept(identity: identity, samples: [0.2, 0.4])
        state.accept(identity: identity, samples: [0.3, 0.5])
        #expect(state.identity == identity)
        #expect(state.phase == .realEnvelope)
        #expect(state.samples == [0.3, 0.5])
    }

    @Test("A newer playback session returns to preparing until its PCM arrives")
    func newScopeSessionPrepares() {
        var state = ProgressiveAudioScopeState()
        state.accept(
            identity: AudioScopeRenderIdentity(videoID: "video", generation: 1),
            samples: [0.2, 0.6]
        )
        state.accept(
            identity: AudioScopeRenderIdentity(videoID: "video", generation: 2),
            samples: []
        )
        #expect(state.phase == .preparing)
        #expect(state.samples.isEmpty)
    }

    @Test("Envelope updates interpolate instead of replacing all bars")
    func envelopeInterpolation() {
        let midpoint = AudioScopeCadencePolicy.interpolate(
            from: [0, 1, 0.5],
            to: [1, 0, 0.5],
            progress: 0.5
        )
        #expect(midpoint == [0.5, 0.5, 0.5])
        #expect(AudioScopeCadencePolicy.interpolate(
            from: [0, 1],
            to: [1, 0],
            progress: 1
        ) == [1, 0])
    }
}
