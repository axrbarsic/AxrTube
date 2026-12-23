import AVFoundation
import Testing
@testable import AxrTube

@Suite("Receiver seek: actual clock and command ownership")
struct AirPlaySeekOwnershipTests {
    @Test func wrongClockRetriesOnlyOnceAndNeverPlaysAtZeroOnTimeout() {
        var policy = AirPlaySeekVerification()
        #expect(policy.step(target: 412, observed: 0, canAttempt: true, elapsed: .zero) == .issue)
        #expect(policy.step(target: 412, observed: 1.01, canAttempt: true, elapsed: .seconds(2)) == .wait)
        #expect(policy.step(target: 412, observed: 4.2, canAttempt: true, elapsed: .seconds(4)) == .issue)
        #expect(policy.step(target: 412, observed: 7, canAttempt: true, elapsed: .seconds(11)) == .wait)
        #expect(policy.step(target: 412, observed: 9, canAttempt: true, elapsed: .seconds(15)) == .timedOut)
        #expect(policy.attempts == 2)
    }

    @Test func oneOptimisticReadDoesNotConfirmAndJumpingBackClearsEvidence() {
        var policy = AirPlaySeekVerification()
        #expect(policy.step(target: 412, observed: 412, canAttempt: true, elapsed: .zero) == .wait)
        #expect(policy.step(target: 412, observed: 0.1, canAttempt: true, elapsed: .milliseconds(150)) == .issue)
        #expect(policy.step(target: 412, observed: 411.75, canAttempt: true, elapsed: .milliseconds(350)) == .wait)
        #expect(policy.step(target: 412, observed: 411.75, canAttempt: true, elapsed: .milliseconds(350)) == .wait)
        #expect(policy.step(target: 412, observed: 411.77, canAttempt: true, elapsed: .milliseconds(500)) == .confirmed)
    }

    @Test func lateWakeCannotAutoStartAndSmallPositiveTargetIsNotZero() {
        var policy = AirPlaySeekVerification()
        #expect(policy.step(target: 1.3, observed: 0, canAttempt: true, elapsed: .zero) == .issue)
        #expect(policy.step(target: 1.3, observed: 1.3, canAttempt: true, elapsed: .seconds(14)) == .wait)
        #expect(policy.step(target: 1.3, observed: 1.3, canAttempt: true, elapsed: .seconds(120)) == .timedOut)
    }

    @Test func emptyRangesMayBeProbedButAnAdvertisedWindowMustCoverTheActualTarget() {
        let target = CMTime(seconds: 90, preferredTimescale: 600)
        let before = CMTimeRange(start: .zero, duration: CMTime(seconds: 20, preferredTimescale: 600))
        let available = CMTimeRange(start: .zero, duration: CMTime(seconds: 100, preferredTimescale: 600))
        #expect(!AirPlaySeekVerification.canProbe(ready: false, ranges: [], target: target))
        #expect(AirPlaySeekVerification.canProbe(ready: true, ranges: [], target: target))
        #expect(!AirPlaySeekVerification.canProbe(ready: true, ranges: [before], target: target))
        #expect(AirPlaySeekVerification.canProbe(ready: true, ranges: [available], target: target))
    }

    @MainActor @Test func successfulNativeCallbackCannotFinishAReceiverSeekOrConsumeANewerIntent() {
        let vm = PlaybackViewModel()
        let item = AVPlayerItem(asset: AVMutableComposition())
        vm.player.replaceCurrentItem(with: item)
        defer { vm.cancelVerifiedAirPlaySeek(); vm.player.replaceCurrentItem(with: nil) }
        let owner = installOwner(vm, item: item, at: 412)
        vm.finishPlaybackSeek(item, sequence: owner.sequence,
                              target: 412, finished: true)
        #expect(vm.ownsAirPlaySeek(owner))
        #expect(vm.pendingSeekTarget == 412)
        vm.isQualityChangePending = true
        vm.seek(to: 35) // owned by the next graph; no actual player seek needed in this test
        #expect(!vm.ownsAirPlaySeek(owner))
        vm.finishPlaybackSeek(item, sequence: owner.sequence,
                              target: 412, finished: true)
        #expect(vm.pendingSeekTarget == 35)
    }

    @MainActor @Test func wrongItemCannotStartAndExplicitPauseOrPlayOwnsTheDeferredStart() {
        let vm = PlaybackViewModel()
        let item = AVPlayerItem(asset: AVMutableComposition())
        let replacement = AVPlayerItem(asset: AVMutableComposition())
        vm.player.replaceCurrentItem(with: item)
        defer { vm.cancelVerifiedAirPlaySeek(); vm.player.replaceCurrentItem(with: nil) }
        let owner = installOwner(vm, item: item, at: 412)
        vm.route.interruption.selectedItem()
        #expect(!vm.deferStartUntilAirPlaySeek(replacement, rate: 1))
        #expect(vm.deferStartUntilAirPlaySeek(item, rate: 1))
        #expect(owner.deferredStart != nil)
        vm.cancelDeferredAirPlayStart()
        vm.route.interruption.userPaused()
        #expect(owner.deferredStart == nil)
        #expect(vm.deferStartUntilAirPlaySeek(item, rate: 1)) // blocked, but must not arm Play
        #expect(owner.deferredStart == nil)
        _ = vm.route.interruption.userRequestedPlay()
        vm.allowExplicitStartDuringVerifiedAirPlaySeek()
        #expect(!vm.deferStartUntilAirPlaySeek(item, rate: 1))
        #expect(vm.ownsAirPlaySeek(owner)) // manual Play did not invent a successful seek
        vm.player.replaceCurrentItem(with: replacement)
        #expect(!vm.ownsAirPlaySeek(owner))
    }

    @MainActor @Test func systemResumeCannotDoubleCommandOrFollowOwnerIntoANewSelection() {
        let vm = PlaybackViewModel()
        let item = AVPlayerItem(asset: AVMutableComposition())
        vm.player.replaceCurrentItem(with: item)
        defer { vm.cancelVerifiedAirPlaySeek(); vm.player.replaceCurrentItem(with: nil) }
        _ = installOwner(vm, item: item, at: 95)
        vm.route.interruption.selectedItem()
        let intent = vm.route.generation
        #expect(vm.deferStartUntilAirPlaySeek(item, rate: 1))
        var results: [Bool] = []
        #expect(!vm.deferResumeUntilSeek(item, generation: intent &+ 1) { results.append($0) })
        #expect(vm.deferResumeUntilSeek(item, generation: intent) { results.append($0) })
        #expect(vm.deferResumeUntilSeek(item, generation: intent) { results.append($0) })
        vm.cancelVerifiedAirPlaySeek()
        vm.cancelVerifiedAirPlaySeek()
        #expect(results == [false])
        #expect(vm.pendingSeekTarget == nil)
        #expect(vm.player.rate == 0)
    }

    @MainActor private func installOwner(_ vm: PlaybackViewModel, item: AVPlayerItem, at target: Double) -> AirPlaySeekOwner {
        vm.pendingSeekTarget = target
        vm.seekSequence &+= 1
        let owner = AirPlaySeekOwner(item: item, sequence: vm.seekSequence, target: target, holdsStart: true)
        vm.airPlaySeekOwner = owner
        return owner
    }
}
