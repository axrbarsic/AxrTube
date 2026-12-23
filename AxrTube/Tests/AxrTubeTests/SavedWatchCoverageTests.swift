import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor
@Suite("Auto-removal needs unique media-time evidence for the same pin")
struct SavedWatchCoverageTests {
    @MainActor private final class Fixture {
        let suite = "axr-watch-tests-" + UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        lazy var defaults = UserDefaults(suiteName: suite)!
        lazy var cache = StreamSegmentCache(root: root.appendingPathComponent("cache"))
        lazy var library = PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache)
        var settings = AppSettings()
        var clock = 0.0
        lazy var service = SavedStreamService(library: library, defaults: defaults, settings: { self.settings }, clock: { self.clock })

        func open() async {
            settings.deleteSavedAfterWatching = true
            _ = await library.pin(Video(id: "a", title: "A", channelTitle: ""), progress: 0, isComplete: false)
            service.playbackMoved(from: nil, to: "a")
        }
        func sample(_ position: Int, duration: Double = 100) {
            service.playbackProgress(videoID: "a", time: Double(position), duration: duration,
                                     rate: 1, transport: 1, isPlaying: true)
            clock += 1
        }
        func clean() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test func seekingStraightToTheEndAndRewatchingOneSectionProtectsFile() async {
        let f = Fixture(); defer { f.clean() }; await f.open()
        for _ in 0..<4 {
            for time in 0...20 { f.sample(time) }
            f.service.playbackDiscontinuity(videoID: "a")
        }
        f.sample(96); f.sample(97); f.sample(98)
        f.service.playbackMoved(from: "a", to: nil)
        await f.service.waitForLocalOperation("a")
        #expect(f.library.entry("a")?.watchedAt == nil)
        #expect(await f.cache.isPinned("a"))
    }

    @Test func qualifyingPlaybackRemovesOnlyAfterActualDeparture() async {
        let f = Fixture(); defer { f.clean() }; await f.open()
        for time in 0...93 { f.sample(time) }
        #expect(f.library.entry("a")?.watchedAt != nil)
        #expect(await f.cache.isPinned("a"))
        f.service.playbackMoved(from: "a", to: "b")
        await f.service.waitForLocalOperation("a")
        #expect(f.library.entry("a") == nil)
        #expect(!(await f.cache.isPinned("a")))
        #expect(f.defaults.stringArray(forKey: "axr.savedStreams.explicitlyRemoved") == ["a"])
    }

    @Test func disableEvenBrieflyOrReopenBeforeScheduledDeleteProtectsFile() async {
        for disable in [true, false] {
            let f = Fixture(); defer { f.clean() }; await f.open()
            for time in 0...93 { f.sample(time) }
            f.service.playbackMoved(from: "a", to: "b")
            if disable {
                f.settings.deleteSavedAfterWatching = false
                f.service.autoDeleteDisabled()
                f.settings.deleteSavedAfterWatching = true
            } else { f.service.playbackMoved(from: "b", to: "a") }
            await f.service.waitForLocalOperation("a")
            #expect(f.library.entry("a") != nil)
            #expect(await f.cache.isPinned("a"))
        }
    }

    @Test func rechecksSettingInsideRemovalEvenWithoutToggleNotification() async {
        let f = Fixture(); defer { f.clean() }; await f.open()
        for time in 0...93 { f.sample(time) }
        f.service.playbackMoved(from: "a", to: nil)
        f.settings.deleteSavedAfterWatching = false
        await f.service.waitForLocalOperation("a")
        #expect(await f.cache.isPinned("a"))
    }

    @Test func delayedRemovalDoesNotTouchReplacementPin() async throws {
        let f = Fixture(); defer { f.clean() }; await f.open()
        let old = try #require(f.library.entry("a"))
        await f.library.remove("a")
        await f.library.pin(old.video, progress: 0, isComplete: false)
        #expect(await f.library.remove("a", expectedPin: old.pinnedAt) == false)
        #expect(await f.cache.isPinned("a"))
    }

    @Test func remoteOnlyRemovalDoesNotEraseAnUnclaimedPinnedDirectory() async {
        let f = Fixture(); defer { f.clean() }
        #expect(await f.cache.pin("orphan"))
        #expect(await f.cache.storeNamed(Data([1, 2, 3]), video: "orphan", name: "sentinel"))
        #expect(f.library.entry("orphan") == nil)
        f.service.remove("orphan")
        await f.service.waitForLocalOperation("orphan")
        #expect(await f.cache.named(video: "orphan", name: "sentinel") == Data([1, 2, 3]))
    }

    @Test func partialSessionsAccumulateAtRealPlaybackSpeedsNotAcrossRestarts() {
        let f = Fixture(); defer { f.clean() }
        let pin = Date()
        var clock = 0.0
        func part(_ coverage: SavedWatchedCoverage, _ from: Int, _ end: Int, rate: Double, transport: UInt) -> Bool {
            var qualified = false
            for time in from...end {
                let crossed = coverage.sample(id: "a", pin: pin, time: Double(time), duration: 100,
                                              rate: rate, transport: transport, playing: true, clock: clock)
                qualified = qualified || crossed
                clock += 1 / rate
            }
            return qualified
        }
        let first = SavedWatchedCoverage(defaults: f.defaults)
        #expect(!part(first, 0, 45, rate: 0.5, transport: 1))
        first.leave()
        let relaunched = SavedWatchedCoverage(defaults: f.defaults)
        #expect(!part(relaunched, 0, 45, rate: 2, transport: 2))
        relaunched.interrupt()
        #expect(part(relaunched, 45, 95, rate: 2, transport: 2))
        relaunched.leave()
        #expect(!relaunched.sample(id: "a", pin: pin.addingTimeInterval(2), time: 99, duration: 100,
                                   rate: 1, transport: 3, playing: true, clock: clock))
    }
}
