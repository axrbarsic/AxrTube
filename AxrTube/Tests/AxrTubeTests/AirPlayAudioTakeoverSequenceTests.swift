import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

// Runs against a real AVPlayerItem without a network request, a television, or a
// physical phone. Core Audio's choice of route is deliberately not under test.
@Suite("AirPlay interruption and passive route return", .serialized) @MainActor
struct AirPlayAudioTakeoverSequenceTests {
    @Test(arguments: [false, true])
    func lostReceiverDoesNotRebuildOrStartOnThePhone(routeObservedFirst: Bool) async throws {
        let bytes = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        var settings = AppSettings()
        settings.historyState = .disabled
        settings.autoplayEnabled = false
        let audio = FakeAudioSystem()
        let vm = PlaybackViewModel(settings: settings, audio: audio)
        vm.player.isMuted = true
        vm.player.allowsExternalPlayback = false
        defer {
            vm.cancelStreamTransition()
            vm.player.pause()
            vm.player.replaceCurrentItem(with: nil)
        }

        // This is logically an online item already handed to the receiver.
        // The on-disk test asset supplies deterministic bytes, not an offline
        // download record (Video.localFileURL intentionally remains nil).
        let video = Video(id: "route-return-fixture", title: "Fixture", channelTitle: "Fixture")
        let item = AVPlayerItem(url: bytes)
        vm.currentVideo = video
        vm.route.interruption.selectedItem()
        vm.player.replaceCurrentItem(with: item)
        try await waitUntil { item.status == .readyToPlay }
        vm.seek(to: 19)
        try await waitUntil { vm.pendingSeekTarget == nil && abs(vm.player.currentTime().seconds - 19) < 0.25 }
        vm.returnFromExternalVideoID = video.id
        vm.isAirPlaying = true
        vm.engine.noteAdvancing()
        // Synthetic receiver ID, consumed only by the production in-memory route gate.
        audio.airPlayPort = "fixture-tv"
        vm.route.observeOutput()
        if routeObservedFirst {
            // Network/audio route observations need not wait for the interruption
            // callback. A fix that only checks isHandling is insufficient.
            audio.airPlayPort = nil
            vm.reconcileAirPlayRoute()
            #expect(vm.modeRebuildID == nil)
        }

        // iOS delivers a mandatory system interruption, not an optional hint.
        audio.send(.interruptionBegan(routeDisconnected: false))
        audio.moveRoute(to: nil, .configuration)

        // The external-video observation catches up; ready-item reconciliation
        // can follow again. Neither event is a user request to change sources.
        audio.airPlayPort = nil
        vm.reconcileAirPlayRoute()
        #expect(vm.modeRebuildID == nil)
        vm.applyAudioOnlyDecision()
        #expect(vm.modeRebuildID == nil)
        #expect(vm.player.currentItem === item)
        #expect(abs(vm.player.currentTime().seconds - 19) < 0.25)
        #expect(vm.player.rate == 0)
        #expect(!vm.isPlaying)
        #expect(vm.route.interruption.isHandling)
        #expect(!vm.route.allowsPlayback)

        // An eventual system end is not permission to wake the speaker or a
        // *different* television just because the old item is ready to start.
        audio.send(.interruptionEnded(shouldResume: true))
        #expect(!vm.route.interruption.isHandling)
        #expect(!vm.route.interruption.mayResumeOnOutput(externalPort: nil))
        #expect(!vm.route.interruption.mayResumeOnOutput(externalPort: "different-fixture-tv"))
        #expect(vm.player.rate == 0)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}
