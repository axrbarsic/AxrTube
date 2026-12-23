import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Installed item timeline") @MainActor
struct PlaybackItemTimelineTests {
    @Test func localSwitchClearsQualityWaitAndSupportsScrubbing() async throws {
        let saved = SavedFileFixture()
        let first = try await saved.audio("local-switch-a", title: "A", file: "fixture.m4a")
        let second = try await saved.audio("local-switch-b", title: "B", file: "fixture.m4a")
        let vm = PlaybackViewModel()
        vm.library = saved.library
        vm.settings.historyState = .disabled
        vm.player.isMuted = true
        defer {
            vm.player.pause()
            vm.player.replaceCurrentItem(with: nil)
            saved.remove()
        }
        vm.load(video: first)
        try await waitUntil { vm.duration > 0 && vm.currentTime > 0.1 }
        vm.isQualityChangePending = true
        let stale = vm.session
        vm.load(video: second)
        #expect(!vm.isQualityChangePending)
        try await waitUntil { vm.duration > 0 && vm.currentTime > 0.1 }
        let current = try #require(vm.player.currentItem)
        await #expect(throws: CancellationError.self) { try await vm.open(first, session: stale) }
        #expect(vm.player.currentItem === current)
        #expect(vm.currentVideo?.id == second.id)

        vm.beginScrubbing()
        vm.updateScrub(to: 20)
        vm.commitScrub()
        try await waitUntil { vm.player.currentTime().seconds >= 19.9 && vm.currentTime >= 19.9 }
        #expect(!vm.isScrubbing)
        #expect(vm.duration > 50)
    }

    @Test func rapidSkipsUsePendingTargetAndScrubsAreNotTimeDebounced() async throws {
        let fixture = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let vm = PlaybackViewModel()
        let item = AVPlayerItem(url: fixture)
        vm.player.replaceCurrentItem(with: item)
        defer { vm.stop(discardItem: true) }
        try await waitUntil { item.status == .readyToPlay }

        vm.currentTime = 10
        vm.seekRelative(seconds: 10)
        vm.seekRelative(seconds: 10)
        #expect(vm.pendingSeekTarget == 30)
        try await waitUntil { vm.pendingSeekTarget == nil && abs(vm.currentTime - 30) < 0.1 }

        vm.beginScrubbing()
        vm.updateScrub(to: 12)
        vm.commitScrub()
        vm.beginScrubbing()
        vm.updateScrub(to: 25)
        vm.commitScrub()
        #expect(vm.pendingSeekTarget == 25)
        try await waitUntil { vm.pendingSeekTarget == nil && abs(vm.currentTime - 25) < 0.1 }
    }

    @Test func previousWalksHistoryAndSameIDDoesNotReuseOlderGeneration() {
        let vm = PlaybackViewModel()
        defer { vm.stop(discardItem: true) }
        for id in ["A", "B", "C"] {
            vm.load(video: Video(id: id, title: id, channelTitle: "Fixture"))
        }
        let stale = vm.session
        vm.playPrevious()
        #expect(vm.currentVideo?.id == "B")
        vm.playPrevious()
        #expect(vm.currentVideo?.id == "A")
        #expect(!vm.hasPrevious)

        vm.load(video: Video(id: "C", title: "C", channelTitle: "Fixture"))
        #expect(!stale.isActive)
        #expect(vm.session.isActive && vm.session !== stale)
    }

    @Test func endedPlaybackDoesNotRestartWhenAppBecomesActive() {
        let vm = PlaybackViewModel()
        vm.settings.historyState = .disabled
        vm.settings.autoplayEnabled = false
        vm.settings.shuffleEnabled = false
        vm.settings.loopEnabled = false
        vm.player.replaceCurrentItem(with: AVPlayerItem(asset: AVMutableComposition()))
        vm.route.interruption.selectedItem()
        vm.engine.noteAdvancing()
        vm.handlePlaybackEnd()
        vm.handleForeground()
        #expect(vm.videoEnded)
        #expect(!vm.isPlaying)
        #expect(vm.player.rate == 0)
        #expect(!vm.route.allowsPlayback)
        vm.stop(discardItem: true)
    }

    @Test func finiteReadinessDeadlineAndOutputDisconnectDoNotAllowDelayedStart() async {
        let untouched = AVPlayerItem(asset: AVMutableComposition())
        #expect(await PlaybackViewModel.waitForPlaybackItemStatus(untouched, timeout: .milliseconds(25)) == nil)

        var state = AudioInterruptionStateMachine()
        state.selectedItem()
        _ = state.routeBecameUnavailable(wasPlaying: true)
        #expect(state.userWantsPlayback)
        #expect(!state.allowsAutomaticPlayback)
        _ = state.routeBecameAvailable()
        #expect(!state.allowsAutomaticPlayback)
        _ = state.userRequestedPlay()
        #expect(state.allowsAutomaticPlayback)
    }

    private func waitUntil(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !predicate() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(predicate())
    }

    @Test func localMediaPublishesDurationWithoutNetworkMetadataOrPlayerView() async throws {
        let fixture = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let vm = PlaybackViewModel()
        let item = AVPlayerItem(url: fixture)
        vm.player.replaceCurrentItem(with: item)
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while vm.duration == 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(item.status != .failed)
        #expect(vm.duration > 0)
        #expect(abs(vm.duration - item.duration.seconds) < 0.01)
        #expect(vm.player.rate == 0)
        vm.player.replaceCurrentItem(with: nil)
    }

    @Test func replacedItemCannotPublishLateDuration() {
        let vm = PlaybackViewModel()
        let stale = AVPlayerItem(asset: AVMutableComposition())
        let current = AVPlayerItem(asset: AVMutableComposition())
        vm.player.replaceCurrentItem(with: current)
        vm.publishItemDuration(30, from: current)
        vm.publishItemDuration(900, from: stale)
        #expect(vm.duration == 30)
        vm.publishItemDuration(.infinity, from: current)
        vm.publishItemDuration(.nan, from: current)
        vm.publishItemDuration(0, from: current)
        #expect(vm.duration == 30)
        vm.player.replaceCurrentItem(with: nil)
    }

    @Test func unknownDurationDoesNotZeroObservedPosition() {
        #expect(PlaybackPositionPolicy.displayedPosition(observed: 42, duration: 0) == 42)
        #expect(PlaybackPositionPolicy.displayedPosition(observed: 42, duration: .nan) == 42)
        #expect(PlaybackPositionPolicy.displayedPosition(observed: 42, duration: .infinity) == 42)
        #expect(PlaybackPositionPolicy.displayedPosition(observed: 42, duration: 30) == 30)
        #expect(PlaybackPositionPolicy.displayedPosition(observed: .nan, duration: 30) == 0)
        #expect(PlaybackPositionPolicy.displayedPosition(observed: -4, duration: 30) == 0)
    }
}
