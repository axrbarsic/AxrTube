import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("AirPlay audio mixing policy")
struct AirPlayAudioMixingPolicyTests {
    @Test func mixesOnlyWhenOptedInWithConfirmedAirPlayAndCompatiblePolicy() {
        func mixing(_ preference: Bool, _ airPlay: Bool, _ defaultPolicy: Bool) -> Bool {
            // This calls the same policy for audio-only / mirroring, where
            // AVPlayer can report that external video playback is not active.
            AirPlayAudioMixingPolicy.allowsMixing(
                preferenceEnabled: preference, airPlayOutputActive: airPlay,
                usesDefaultRouteSharing: defaultPolicy
            )
        }
        #expect(mixing(true, true, true))
        #expect(!mixing(false, true, true))
        #expect(!mixing(true, false, true))
        #expect(!mixing(true, true, false))
    }
}

@Suite("AirPlay zero-rate classification")
struct AirPlayZeroRatePolicyTests {
    @Test func configurationChangeDoesNotCancelDelayedAirPlayPause() {
        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        let observed = state.generation
        if !AirPlayRoutePausePolicy.preservePauseWindow(
            airPlay: true, ready: true, paused: true, playingIntent: true, pendingPause: false
        ) { _ = state.routeBecameAvailable() }
        #expect(state.generation == observed)
        #expect(AirPlayRoutePausePolicy.preservePauseWindow(
            airPlay: true, ready: true, paused: true, playingIntent: false, pendingPause: true
        ))
        state.userPaused()
        #expect(!state.allowsAutomaticPlayback)
        #expect(state.generation != observed)
        _ = state.userRequestedPlay()
        #expect(state.allowsAutomaticPlayback)
    }

    @Test func activePlaybackAndOtherRoutesKeepNormalInvalidation() {
        #expect(!AirPlayRoutePausePolicy.preservePauseWindow(
            airPlay: false, ready: true, paused: true, playingIntent: true, pendingPause: true
        ))
        #expect(!AirPlayRoutePausePolicy.preservePauseWindow(
            airPlay: true, ready: true, paused: false, playingIntent: true, pendingPause: false
        ))
        #expect(!AirPlayRoutePausePolicy.preservePauseWindow(
            airPlay: true, ready: false, paused: true, playingIntent: true, pendingPause: false
        ))
    }

    @Test func readyAirPlayPauseRequiresPositiveBufferEvidence() {
        func classify(
            _ timeControl: AVPlayer.TimeControlStatus,
            _ reason: AVPlayer.WaitingReason? = nil,
            empty: Bool = false, stalled: Bool = false,
            airPlay: Bool = true, ready: Bool = true
        ) -> AirPlayZeroRatePolicy.Decision {
            AirPlayZeroRatePolicy.decide(
                airPlayAudioOutput: airPlay, itemReady: ready, timeControl: timeControl,
                waitingReason: reason, bufferIsEmpty: empty, recentMatchingStall: stalled
            )
        }
        #expect(classify(.paused) == .preserveUnattributedPause)
        #expect(classify(.paused, .evaluatingBufferingRate) == .preserveUnattributedPause)
        #expect(classify(.paused, .toMinimizeStalls) == .preserveUnattributedPause)
        #expect(classify(.paused, empty: true) == .preserveUnattributedPause)
        #expect(classify(.waitingToPlayAtSpecifiedRate, empty: true) == .useExistingRecovery)
        #expect(classify(.playing) == .leavePlayerAlone)
        #expect(classify(.playing, empty: true, stalled: true) == .leavePlayerAlone)
        #expect(classify(.paused, stalled: true) == .useExistingRecovery)
        #expect(classify(.waitingToPlayAtSpecifiedRate, .toMinimizeStalls) == .useExistingRecovery)
        #expect(classify(.waitingToPlayAtSpecifiedRate, .evaluatingBufferingRate) == .useExistingRecovery)
        #expect(classify(.waitingToPlayAtSpecifiedRate, .noItemToPlay) == .leavePlayerAlone)
        #expect(classify(.waitingToPlayAtSpecifiedRate) == .leavePlayerAlone)
        #expect(classify(.paused, airPlay: false) == .useExistingRecovery)
        #expect(classify(.paused, ready: false) == .useExistingRecovery)
    }
}

@Suite("Local AirPlay resume position")
struct LocalAirPlayResumePositionTests {
    @Test func requiresMeaningfulPriorPositionAwayFromEnd() {
        #expect(!AirPlayVODTimeline.canAnchor(position: 2.9, duration: 100))
        #expect(!AirPlayVODTimeline.canAnchor(position: 25, duration: .nan))
        #expect(!AirPlayVODTimeline.canAnchor(position: 98, duration: 100))
        #expect(AirPlayVODTimeline.canAnchor(position: 25, duration: 100))
    }

    @Test func settlesOnNormalResumeAndRequiresTwoAdvancingLowSamples() {
        let owner = AirPlayVODTimeline.Owner(video: "v", item: ObjectIdentifier(Self.self), playback: 1, seek: 1)
        func run(_ clock: [Double]) -> AirPlayVODTimeline.Sample {
            var state = AirPlayVODTimeline()
            _ = state.begin(owner: owner, observed: 25, duration: 100, now: 0)
            state.permitCorrection(owner: owner, now: 0)
            var result = AirPlayVODTimeline.Sample(position: .nan)
            for (i, time) in clock.enumerated() {
                result = state.observe(owner: owner, observed: time, duration: 100,
                    now: Double(i) / 10, external: true, playing: true, anchorSeekable: true)
            }
            return result
        }
        #expect(run([25.2]) == .init(position: 25.2))
        #expect(run([0]) == .init(position: 25))
        #expect(run([0, 0]) == .init(position: 25))
        #expect(run([0, 0.2]) == .init(position: 25, correction: 25))
        #expect(run([0, 0.05]) == .init(position: 25))
        #expect(run([0.2, 0.1]) == .init(position: 25))
        #expect(run([0, .nan]) == .init(position: 25))
        #expect(run([1.01]) == .init(position: 25)) // Never call a lone low sample a confirmed rewind.
        #expect(run([1.01, 1.2]) == .init(position: 25, correction: 25))
    }
}

@Suite("Playback transport lifecycle") @MainActor
struct PlaybackTransportLifecycleTests {
    @Test func localReadinessTimeoutDetachesBeforeDelayedAssetCanPlay() async throws {
        let fixture = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let source = try DeferredAudioFixture(file: fixture)
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        let video = try installVideoSelection(on: vm)
        let item = AVPlayerItem(asset: source.asset)
        vm.playLocalItem(item, video: video, label: "delayed fixture", readinessTimeout: .milliseconds(80))
        // Simulate a Play request already queued while the transport is preparing.
        vm.player.play()
        #expect(vm.isLoading)
        try await waitUntil { vm.error != nil }
        #expect((vm.error as? PlaybackTransportError) == .localPreparationTimedOut)
        #expect(!vm.isLoading)
        #expect(!vm.isPlaying)
        #expect(vm.player.currentItem == nil)

        source.release()
        // The same asset becomes usable once its local bytes are released.
        let control = AVPlayerItem(asset: source.asset)
        let controlPlayer = AVPlayer(playerItem: control)
        try await waitUntil { control.status != .unknown }
        #expect(control.status == .readyToPlay)
        #expect(vm.player.rate == 0)
        #expect(vm.player.currentItem == nil)
        withExtendedLifetime((source, controlPlayer)) {}
    }

    @Test func earlyLocalFailureReopensTheSameFileOnlyOnce() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        let video = try installVideoSelection(on: vm)
        let url = try #require(video.localFileURL)
        let item = AVPlayerItem(url: url)
        vm.player.replaceCurrentItem(with: item)

        #expect(!vm.recoverInstalledFileAtStartup(AVPlayerItem(url: url)))
        vm.pausePlayback(reason: "test pause")
        #expect(!vm.recoverInstalledFileAtStartup(item))
        vm.route.interruption.selectedItem()
        #expect(vm.recoverInstalledFileAtStartup(item))
        #expect(vm.recoverInstalledFileAtStartup(item))
        try await waitUntil { vm.player.currentItem !== item && vm.localTransportRepairTask == nil }
        let replacement = try #require(vm.player.currentItem)
        #expect((replacement.asset as? AVURLAsset)?.url == url)
        #expect(!vm.recoverInstalledFileAtStartup(replacement))
        #expect(vm.sourceSearchTask == nil)
    }

    @Test func earlyLocalRecoveryRejectsAMismatchedFile() throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        _ = try installVideoSelection(on: vm)
        vm.currentVideo?.localFileURL = try fixtureURL().deletingLastPathComponent()
            .appendingPathComponent("different.m4a")
        let item = AVPlayerItem(url: try fixtureURL())
        vm.player.replaceCurrentItem(with: item)
        #expect(!vm.recoverInstalledFileAtStartup(item))
        #expect(vm.localTransportRepairTask == nil)
        #expect(vm.sourceSearchTask == nil)
    }

    @Test func failedToEndIsObservedImmediatelyAndCannotAffectReplacement() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        _ = try installVideoSelection(on: vm)
        vm.currentVideo?.localFileURL = nil // exercise terminal failure, not downloaded-file repair
        let old = AVPlayerItem(url: try fixtureURL())
        let replacement = AVPlayerItem(url: try fixtureURL())
        vm.player.replaceCurrentItem(with: old)
        vm.observeItemLifecycle(old)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: old)
        vm.invalidatePlaybackWork()
        vm.player.replaceCurrentItem(with: replacement)
        vm.observeItemLifecycle(replacement)
        try await Task.sleep(for: .milliseconds(50))
        #expect(vm.error == nil)
        #expect(vm.player.currentItem === replacement)

        vm.engine.prepare()
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: replacement)
        try await waitUntil { vm.error != nil }
        #expect((vm.error as? PlaybackTransportError) == .failedWhilePlaying)
        #expect(vm.player.currentItem == nil)
        #expect(!vm.isLoading)
        #expect(!vm.videoEnded)
    }

    @Test func localStallDoesNotStartNetworkRecovery() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        let video = try installVideoSelection(on: vm)
        let file = try #require(video.localFileURL)
        let item = AVPlayerItem(url: file)
        vm.player.replaceCurrentItem(with: item)
        vm.observeItemLifecycle(item)
        try await waitUntil { item.status == .readyToPlay }
        vm.beginStallRecovery(item: item, source: "test")
        #expect(vm.playbackProgressItem === item)
        #expect(vm.stallRecoveryTask == nil)
        #expect(vm.sourceSearchTask == nil)
        vm.pausePlayback(reason: "test pause")
        #expect(vm.playbackProgressTask == nil)
    }

    @Test func readyItemWithNoClockProgressTimesOutUnlessPaused() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        _ = try installVideoSelection(on: vm)
        vm.currentVideo?.localFileURL = nil // use the fixture without opting into local repair
        let item = AVPlayerItem(url: try fixtureURL())
        vm.player.replaceCurrentItem(with: item)
        try await waitUntil { item.status == .readyToPlay }

        vm.watchPlaybackProgress(of: item, timeout: .milliseconds(50))
        vm.pausePlayback(reason: "test pause")
        try await Task.sleep(for: .milliseconds(300))
        #expect(vm.error == nil)
        #expect(vm.player.currentItem === item)

        vm.route.interruption.selectedItem()
        vm.watchPlaybackProgress(of: item, timeout: .milliseconds(50))
        try await waitUntil { vm.error != nil }
        #expect((vm.error as? PlaybackTransportError) == .startupDidNotAdvance)
        #expect(vm.player.currentItem == nil)
    }

    @Test func rejectedLocalSeeksRepairOnceAndUseLatestTargetWithoutUnpausing() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        _ = try installVideoSelection(on: vm)
        let item = AVPlayerItem(url: try fixtureURL())
        vm.player.replaceCurrentItem(with: item)
        vm.observeItemLifecycle(item)
        try await waitUntil { item.status == .readyToPlay }
        vm.pausePlayback(reason: "test pause")
        vm.currentTime = 4.25
        // Inject two genuine failures for the same graph before its repair runs.
        for target in [10.0, 25.0] {
            vm.seekSequence &+= 1
            vm.pendingSeekTarget = target
            vm.finishPlaybackSeek(item, sequence: vm.seekSequence, target: target, finished: false)
        }
        #expect(vm.localTransportRepairTask != nil)
        try await waitUntil { vm.player.currentItem !== item && vm.pendingSeekTarget == nil && abs(vm.currentTime - 25) < 0.1 }
        #expect(vm.player.rate == 0)
        #expect(!vm.isPlaying)
        #expect(vm.error == nil)
        #expect(vm.sourceSearchTask == nil)
    }

    @Test func confirmedSeekToZeroOverridesStaleClockPolicy() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        _ = try installVideoSelection(on: vm)
        let item = AVPlayerItem(url: try fixtureURL())
        vm.player.replaceCurrentItem(with: item)
        try await waitUntil { item.status == .readyToPlay }
        vm.seek(to: 20)
        try await waitUntil { vm.pendingSeekTarget == nil && abs(vm.currentTime - 20) < 0.1 }
        let stale = vm.seekSequence
        vm.seek(to: 0)
        vm.finishPlaybackSeek(item, sequence: stale, target: 20, finished: false)
        try await waitUntil { vm.pendingSeekTarget == nil && vm.currentTime < 0.1 }
        #expect(vm.localTransportRepairTask == nil)
    }

    @Test func foregroundUsesPlayIntentWithoutStartingAnExplicitlyPausedTrack() async throws {
        let vm = makePlayer()
        defer { vm.stop(discardItem: true) }
        _ = try installVideoSelection(on: vm)
        let item = AVPlayerItem(url: try fixtureURL())
        vm.player.replaceCurrentItem(with: item)
        try await waitUntil { item.status == .readyToPlay }
        vm.settings.backgroundPlaybackEnabled = true
        vm.handleBackground()
        vm.handleForeground()
        try await waitUntil { vm.player.currentTime().seconds > 0.1 }
        #expect(vm.player.currentItem === item)

        vm.pausePlayback(reason: "test pause")
        vm.handleBackground()
        vm.handleForeground()
        #expect(vm.player.rate == 0)
        #expect(vm.playbackProgressTask == nil)
        #expect(!vm.isPlaying)
    }

    private func fixtureURL() throws -> URL {
        try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
    }

    private func makePlayer() -> PlaybackViewModel {
        let vm = PlaybackViewModel()
        vm.settings.historyState = .disabled
        vm.settings.autoplayEnabled = false
        vm.player.isMuted = true
        return vm
    }

    private func installVideoSelection(on vm: PlaybackViewModel) throws -> Video {
        var video = Video(id: "transport-fixture", title: "Fixture", channelTitle: "Local")
        video.localFileURL = try fixtureURL()
        video.localMediaKind = .audio
        vm.currentVideo = video
        vm.route.interruption.selectedItem()
        return video
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}

/// Feeds only a bundled local fixture. Requests and state stay on the delegate queue.
final class DeferredAudioFixture: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    let asset: AVURLAsset
    private let bytes: Data
    private let queue = DispatchQueue(label: "axrtube.tests.delayed-audio")
    private var waiting: [AVAssetResourceLoadingRequest] = []
    private var released = false

    init(file: URL, resourceURL: URL = URL(string: "axrtube-fixture://local/progressive-audio.m4a")!) throws {
        bytes = try Data(contentsOf: file)
        asset = AVURLAsset(url: resourceURL)
        super.init()
        asset.resourceLoader.setDelegate(self, queue: queue)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if released { provideBytes(to: request) } else { waiting.append(request) }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel request: AVAssetResourceLoadingRequest) {
        waiting.removeAll { $0 === request }
    }

    func release() {
        queue.async { [self] in
            released = true
            for request in waiting where !request.isCancelled { provideBytes(to: request) }
            waiting.removeAll()
        }
    }

    private func provideBytes(to request: AVAssetResourceLoadingRequest) {
        if let content = request.contentInformationRequest {
            content.contentType = "public.mpeg-4-audio"
            content.contentLength = Int64(bytes.count)
            content.isByteRangeAccessSupported = true
        }
        if let data = request.dataRequest {
            let offset = max(0, Int(clamping: max(data.requestedOffset, data.currentOffset)))
            let start = min(offset, bytes.count)
            let count = data.requestsAllDataToEndOfResource ? bytes.count - start : min(data.requestedLength, bytes.count - start)
            if count > 0 { data.respond(with: bytes[start ..< start + count]) }
        }
        request.finishLoading()
    }
}
