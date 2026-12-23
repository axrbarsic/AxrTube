import AVFoundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Stall recovery policy and watcher ownership")
struct RateObserverStallRecoveryTests {
    @Test func onlineStallNeedsTwoNudgesAndThirtySecondsBeforeReload() {
        #expect(decision(growth: 9.99, lastNudge: 10, nudges: 0, elapsed: 10) == .wait)
        #expect(decision(growth: 10, lastNudge: 10, nudges: 0, elapsed: 10) == .nudge)
        #expect(decision(growth: 10, lastNudge: 9.99, nudges: 1, elapsed: 19.99) == .wait)
        #expect(decision(growth: 10, lastNudge: 10, nudges: 1, elapsed: 20) == .nudge)
        #expect(decision(growth: 10, lastNudge: 10, nudges: 2, elapsed: 29.99) == .wait)
        #expect(decision(growth: 10, lastNudge: 10, nudges: 2, elapsed: 30) == .escalate)
    }

    @Test func offlineAndCurrentlyGrowingBuffersDoNotReloadEvenAfterDeadline() {
        #expect(decision(online: false, growth: 300, lastNudge: 300, nudges: 2, elapsed: 300) == .wait)
        #expect(decision(growth: 0.1, lastNudge: 300, nudges: 2, elapsed: 300) == .wait)
    }

    @Test func remoteRangesDoNotCountAsPlayableBuffer() {
        #expect(ContiguousPlaybackBuffer.end(at: 0, ranges: [5...30]) == 0)
        #expect(ContiguousPlaybackBuffer.end(at: 12, ranges: [0...5, 14...30]) == 12)
        #expect(ContiguousPlaybackBuffer.end(at: 12, ranges: [20...40, 12...13]) == 13)
    }

    @Test func adjacentAndOverlappingRangesMergeButRealGapsDoNot() {
        let ranges: [ClosedRange<Double>] = [9...30, 4.02...8, 1...4, 2...3]
        #expect(ContiguousPlaybackBuffer.end(at: 1, ranges: ranges) == 8)
        #expect(ContiguousPlaybackBuffer.end(at: 9, ranges: ranges) == 30)
        #expect(ContiguousPlaybackBuffer.end(at: 1, ranges: [2...3, 1...2]) == 3)
        #expect(ContiguousPlaybackBuffer.end(at: 1, ranges: [2.06...3, 1...2]) == 2)
    }

    @Test func invalidBufferMeasurementsDoNotProduceSeekableData() {
        #expect(ContiguousPlaybackBuffer.end(at: .nan, ranges: [0...4]) == 0)
        #expect(ContiguousPlaybackBuffer.end(at: .infinity, ranges: [0...4]) == 0)
        #expect(ContiguousPlaybackBuffer.end(at: 0, ranges: [0...(.infinity), 0...4]) == 4)
    }

    @Test @MainActor func duplicateAndStaleTriggersCannotReplaceCurrentWatcher() async throws {
        let vm = PlaybackViewModel()
        // Prepare both fixtures: the stale trigger must fail the identity gate,
        // not silently pass this test because its status is still unknown.
        let other = PlaybackViewModel()
        let stale = try await readyItem(on: other)
        let current = try await readyItem(on: vm)
        defer { other.player.replaceCurrentItem(with: nil) }
        vm.route.interruption.selectedItem()
        defer { vm.cancelStallRecovery() }

        vm.beginStallRecovery(item: current, source: "test current")
        let active = try #require(vm.stallRecoveryTask)
        vm.beginStallRecovery(item: current, source: "test duplicate")
        vm.beginStallRecovery(item: stale, source: "test deleted item")

        #expect(vm.stallRecoveryItem === current)
        #expect(!active.isCancelled)
    }

    @Test @MainActor func aPauseCancelsRecoveryEvenWhenAnotherStallArrives() async throws {
        let vm = PlaybackViewModel()
        let item = try await readyItem(on: vm)
        vm.route.interruption.selectedItem()
        defer { vm.cancelStallRecovery() }

        vm.beginStallRecovery(item: item, source: "test before pause")
        let active = try #require(vm.stallRecoveryTask)
        vm.pausePlayback(reason: "test user pause")

        #expect(active.isCancelled)
        #expect(vm.stallRecoveryTask == nil)
        #expect(!vm.route.allowsPlayback)
        vm.beginStallRecovery(item: item, source: "test after pause")
        #expect(vm.stallRecoveryTask == nil)
        #expect(vm.player.rate == 0)
    }

    @Test @MainActor func oldCompletionCannotClearAReplacementOnTheSameItem() async throws {
        let vm = PlaybackViewModel()
        let item = try await readyItem(on: vm)
        vm.route.interruption.selectedItem()
        defer { vm.cancelStallRecovery() }

        vm.beginStallRecovery(item: item, source: "test original")
        let old = try #require(vm.stallRecoveryTask)
        vm.cancelStallRecovery()
        vm.beginStallRecovery(item: item, source: "test replacement")

        await old.value
        #expect(old.isCancelled)
        #expect(vm.stallRecoveryTask != nil)
        #expect(vm.stallRecoveryItem === item)
    }

    @Test @MainActor func staleSourceSearchLeavesNoActiveOwner() async {
        let vm = PlaybackViewModel()
        let stale = Video(id: "not-selected", title: "Stale", channelTitle: "Fixture")
        vm.startSourceSearch(video: stale, error: nil)

        await vm.sourceSearchTask?.value
        #expect(vm.sourceSearchTask == nil)
        #expect(vm.sourceSearchID == nil)
    }

    @Test @MainActor func anEndedItemDoesNotStartStallRecovery() async throws {
        let vm = PlaybackViewModel()
        let item = try await readyItem(on: vm)
        vm.route.interruption.selectedItem()
        vm.videoEnded = true
        defer { vm.cancelStallRecovery() }

        vm.beginStallRecovery(item: item, source: "test video ended")

        #expect(vm.stallRecoveryTask == nil)
    }

    @Test @MainActor func unpreparedItemCannotStartRecovery() throws {
        let vm = PlaybackViewModel()
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let deferred = try DeferredAudioFixture(file: file)
        let item = AVPlayerItem(asset: deferred.asset)
        vm.player.replaceCurrentItem(with: item)
        defer { deferred.release(); vm.player.replaceCurrentItem(with: nil) }
        vm.route.interruption.selectedItem()
        #expect(item.status == .unknown)
        vm.beginStallRecovery(item: item, source: "unprepared fixture")
        #expect(vm.stallRecoveryTask == nil)
    }

    /// The watcher owns a ready item. Exercise the production gate with real
    /// media, without a network request, timing sleeps or status overrides.
    @MainActor private func readyItem(on vm: PlaybackViewModel) async throws -> AVPlayerItem {
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let item = AVPlayerItem(url: file)
        vm.player.replaceCurrentItem(with: item)
        let status = await PlaybackViewModel.waitForPlaybackItemStatus(item)
        try #require(status == .readyToPlay)
        return item
    }

    private func decision(
        online: Bool = true, growth: Double, lastNudge: Double, nudges: Int, elapsed: Double
    ) -> StallRecoveryAction {
        StallRecoveryPolicy.decide(
            networkAvailable: online, secondsSinceBufferGrowth: growth,
            secondsSinceLastNudge: lastNudge, nudges: nudges, secondsStalled: elapsed
        )
    }
}
