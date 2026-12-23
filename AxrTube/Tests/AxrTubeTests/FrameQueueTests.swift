import Testing
@testable import AxrTube

@Suite("Очередь кадров к экрану") struct FrameQueueTests {
    private static let frame = 1.0 / 120

    @Test func steadyFramesAreNeverSkipped() {
        var queue = FrameQueue(), now = 0.0
        for _ in 0..<600 {
            let hasRoom = queue.hasRoom(at: now)
            #expect(hasRoom)
            let sent = queue.send(at: now)
            now += Self.frame
            queue.shown(sent)
        }
        #expect(queue.skipped == 0)
    }

    /// Экран запоздал: пропускается один кадр, дальше снова все подряд.
    @Test func oneHiccupCostsOneFrame() {
        var queue = FrameQueue(), onScreen: [Int] = [], drawn = 0
        for tick in 0..<240 {
            let now = Double(tick) * Self.frame
            // На десятом кадре экран не показал ничего, потом снова показывает по одному.
            if tick != 10, !onScreen.isEmpty { queue.shown(onScreen.removeFirst()) }
            if queue.hasRoom(at: now) { onScreen.append(queue.send(at: now)); drawn += 1 }
        }
        #expect(drawn >= 238 && queue.skipped <= 2, "\(drawn)")
    }

    /// Экран погас и кадры не показаны: после паузы рисование продолжается.
    @Test func forgottenFramesDoNotFreezeThePicture() {
        var queue = FrameQueue()
        for tick in 0..<2 where queue.hasRoom(at: Double(tick) * Self.frame) { _ = queue.send(at: Double(tick) * Self.frame) }
        let soon = queue.hasRoom(at: 0.02), later = queue.hasRoom(at: 0.2)
        #expect(!soon && later)
    }
}
