import AVFoundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Пропуск вставок")
struct SponsorSkipperTests {
    private final class Host: SponsorSkipHost {
        var settings = AppSettings()
        var duration = 100.0
        var log: [String] = []
        func seek(to seconds: Double) { log.append("seek \(seconds)") }
        func handlePlaybackEnd() { log.append("end") }
        func showControls() { log.append("controls") }
        func snapCurrentTime(to seconds: Double) { log.append("snap \(seconds)") }
    }

    private let host = Host(), skipper = SponsorSkipper(), player = AVPlayer()

    init() {
        (skipper.host, skipper.player) = (host, player)
        skipper.segments = [
            SponsorSegment(start: 10, end: 30, category: .intro),
            SponsorSegment(start: 20, end: 25, category: .sponsor),
            SponsorSegment(start: 40, end: 45, category: .filler),
            SponsorSegment(start: 90, end: 98.5, category: .sponsor),
        ]
    }

    @Test func eachCategoryFollowsItsSetting() {
        skipper.check(at: 5)
        #expect(skipper.offer == nil)
        skipper.check(at: 12)
        #expect(skipper.offer?.category == .intro)
        skipper.check(at: 42)
        #expect(skipper.offer == nil && !skipper.isJumping && host.log.isEmpty)
    }

    @Test func skippedSegmentWinsOverTheOverlappingOffer() {
        skipper.check(at: 22)
        #expect(skipper.isJumping && skipper.offer == nil)
    }

    @Test func segmentAtTheVeryEndFinishesTheVideo() {
        skipper.check(at: 92)
        #expect(host.log == ["end"] && !skipper.isJumping)
        host.duration = 200
        skipper.check(at: 92)
        #expect(skipper.isJumping)
    }

    @Test func acceptingTheOfferSeeksPastIt() {
        skipper.check(at: 12)
        skipper.acceptOffer()
        skipper.acceptOffer()
        #expect(host.log == ["seek 30.0", "controls"] && skipper.offer == nil)
    }

    @Test func switchedOffMeansNothingHappens() {
        skipper.check(at: 12)
        host.settings.sponsorBlockEnabled = false
        skipper.check(at: 22)
        #expect(skipper.offer == nil && !skipper.isJumping)
    }

    @Test func newVideoForgetsTheUnfinishedJump() {
        skipper.check(at: 22)
        skipper.reset()
        #expect(!skipper.isJumping && skipper.segments.isEmpty)
    }
}
