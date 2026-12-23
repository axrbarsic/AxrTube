import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Desired and configured stream mode") @MainActor
struct StreamModeArbitrationTests {
    @Test func togglesDuringPreparationReconcileOnceAfterReadinessAndPreservePause() async throws {
        let vm = PlaybackViewModel()
        defer { vm.invalidatePlaybackWork(); vm.player.replaceCurrentItem(with: nil) }
        vm.currentVideo = Video(id: "test-mode-A", title: "A", channelTitle: "fixture")
        vm.player.isMuted = true
        vm.setVideoWanted(false)
        #expect(vm.isAudioOnlyMode)
        #expect(vm.requestedAudioOnlyMode)
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let route = try #require(URL(string: "axrtube-fixture://127.0.0.1/A/progressive-audio.m4a"))
        let fixture = try DeferredAudioFixture(file: file, resourceURL: route)
        let item = AVPlayerItem(asset: fixture.asset)
        vm.noteConfiguredProxy(route, audioOnly: true)
        vm.engine.prepare()
        vm.player.replaceCurrentItem(with: item)
        vm.pausePlayback(reason: "fixture: pause before ready")
        vm.setVideoWanted(true)
        vm.setVideoWanted(false)
        vm.setVideoWanted(true)
        #expect(!vm.requestedAudioOnlyMode)
        #expect(vm.isAudioOnlyMode)
        #expect(vm.streamTransitionTask == nil)

        fixture.release()
        let status = await PlaybackViewModel.waitForPlaybackItemStatus(item)
        try #require(status == .readyToPlay)
        vm.engine.finishPreparing()
        vm.applyAudioOnlyDecision()
        let request = try #require(vm.modeRebuildID)
        #expect(vm.isAudioOnlyMode) // the installed master has not changed yet
        vm.applyAudioOnlyDecision()
        #expect(vm.modeRebuildID == request)
        #expect(vm.player.rate == 0)
        #expect(!vm.route.allowsPlayback)

        // Selecting the next video synchronously revokes the queued rebuild.
        let rebuild = try #require(vm.streamTransitionTask)
        vm.invalidatePlaybackWork()
        vm.player.replaceCurrentItem(with: nil)
        vm.currentVideo = Video(id: "test-mode-B", title: "B", channelTitle: "fixture")
        await rebuild.value
        #expect(rebuild.isCancelled)
        #expect(vm.modeRebuildID == nil)
        #expect(vm.player.currentItem == nil)
    }

    @Test func savedItemReadinessAutomaticallyReplaysTheQueuedVideoRequest() async throws {
        let vm = PlaybackViewModel()
        defer { vm.invalidatePlaybackWork(); vm.player.replaceCurrentItem(with: nil) }
        let video = Video(id: "fixture-mode-\(UUID())", title: "Saved", channelTitle: "fixture")
        vm.currentVideo = video
        vm.route.interruption.selectedItem()
        vm.player.isMuted = true
        vm.setVideoWanted(false)
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let route = try #require(URL(string: "axrtube-fixture://127.0.0.1/saved/progressive-audio.m4a"))
        let fixture = try DeferredAudioFixture(file: file, resourceURL: route)
        vm.noteConfiguredProxy(route, audioOnly: true)
        let item = AVPlayerItem(asset: fixture.asset)
        vm.playLocalItem(item, video: video, label: "test audio master")
        let preparation = try #require(vm.itemObserverTask)
        vm.pausePlayback(reason: "paused while preparing")
        vm.setVideoWanted(true)
        #expect(vm.streamTransitionTask == nil)

        fixture.release()
        // Exercise playLocalItem's actual readiness callback (no manual reconcile).
        await preparation.value
        let rebuild = try #require(vm.streamTransitionTask)
        await rebuild.value // No saved metadata for this random fixture, so no network.
        #expect(!vm.isLoading && !vm.requestedAudioOnlyMode)
        #expect(vm.isAudioOnlyMode)
        #expect(vm.player.currentItem === item && vm.player.rate == 0)
    }

    #if os(iOS)
    @Test func changingPresentationFromDownloadsDoesNotUnpauseTheSameItem() async throws {
        let store = PlayerStateStore(api: InnerTubeAPI())
        let vm = store.vm
        defer { store.stop(discardItem: true) }
        let fixture = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let item = AVPlayerItem(url: fixture)
        let video = Video(id: "fixture-presentation", title: "Saved", channelTitle: "fixture")
        vm.currentVideo = video
        vm.player.isMuted = true
        vm.player.replaceCurrentItem(with: item)
        let status = await PlaybackViewModel.waitForPlaybackItemStatus(item)
        try #require(status == .readyToPlay)
        vm.route.interruption.selectedItem()
        vm.pausePlayback(reason: "test explicit pause")
        store.playAudio(video: video)
        #expect(vm.requestedAudioOnlyMode && vm.player.rate == 0)
        store.playVideo(video: video)
        #expect(store.presentation == .fullScreen)
        #expect(!vm.requestedAudioOnlyMode && vm.player.rate == 0)
        #expect(!vm.route.allowsPlayback)
        #expect(vm.player.currentItem === item)
    }
    #endif

    @Test func oldSessionReceiptDoesNotApplyToNewItemAndLocalAudioStaysAudio() async throws {
        let vm = PlaybackViewModel()
        defer { vm.invalidatePlaybackWork(); vm.player.replaceCurrentItem(with: nil) }
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        vm.currentVideo = Video(id: "test-mode-file", title: "Audio", channelTitle: "fixture")
        vm.currentVideo?.localMediaKind = .audio
        vm.currentVideo?.localFileURL = file
        vm.noteConfiguredProxy(try #require(URL(string: "http://127.0.0.1/stale/master.m3u8")), audioOnly: false)
        let item = AVPlayerItem(url: file)
        vm.player.replaceCurrentItem(with: item)
        let status = await PlaybackViewModel.waitForPlaybackItemStatus(item)
        try #require(status == .readyToPlay)
        vm.applyAudioOnlyDecision()
        vm.setVideoWanted(true)
        #expect(vm.requestedAudioOnlyMode && vm.isAudioOnlyMode)
        #expect(vm.modeRebuildID == nil)
        #expect(vm.player.currentItem === item)
    }
}
