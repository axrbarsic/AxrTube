import Testing
@testable import AxrTubeCore

@Suite("Перемотка касаниями") struct TapSeekTests {
    @Test func tapsInARowAddUp() {
        var seek = TapSeek()
        #expect(!seek.isRunning(at: 0))
        #expect(seek.add(forward: true, at: 1) == 10)
        #expect(seek.isRunning(at: 1.5))
        #expect(seek.add(forward: true, at: 1.5) == 20)
        #expect(seek.add(forward: true, at: 2.1) == 30)
    }

    @Test func pauseOrOtherSideStartsAgain() {
        var seek = TapSeek()
        _ = seek.add(forward: true, at: 1)
        #expect(seek.add(forward: false, at: 1.2) == -10)
        #expect(seek.add(forward: false, at: 1.4) == -20)
        #expect(!seek.isRunning(at: 2.3))
        #expect(seek.add(forward: false, at: 3) == -10)
    }
}
