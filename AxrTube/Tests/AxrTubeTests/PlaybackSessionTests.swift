import AVFoundation
import Foundation
import Testing
@testable import AxrTube

@Suite("Сессия ролика") @MainActor
struct PlaybackSessionTests {
    /// Ответ приходит, только когда его отпустят: порядок задаёт тест, а не часы.
    @MainActor private final class Gate {
        private var waiter: CheckedContinuation<Void, Never>?
        private(set) var isWaiting = false
        func wait() async { await withCheckedContinuation { waiter = $0; isWaiting = true } }
        func open() { waiter?.resume(); waiter = nil }
    }

    private func started(_ gate: Gate) async { while !gate.isWaiting { await Task.yield() } }

    @Test func lateAnswerNeverReachesTheNextVideo() async {
        let engine = PlaybackEngine(), gate = Gate()
        let old = engine.session
        var delivered = false, discarded: [Int] = []
        let task = old.run {
            _ = try await old.wait({ await gate.wait(); return 7 }, discard: { discarded.append($0) })
            delivered = true
        }
        await started(gate)
        engine.beginSession()
        gate.open() // операция не заметила отмену и всё-таки ответила
        await task.value
        #expect(!delivered)
        #expect(discarded == [7])
        #expect(!old.isActive && engine.session.isActive)
        #expect(engine.session.number == old.number + 1)
    }

    @Test func endCancelsEveryTaskAndRefusesNewOnes() async {
        let engine = PlaybackEngine()
        let old = engine.session
        let sleepers = (0..<3).map { _ in old.run { try await old.sleep(.seconds(600)) } }
        engine.beginSession()
        for task in sleepers { await task.value }
        let cancelled = sleepers.filter { $0.isCancelled }.count
        #expect(cancelled == 3)
        var ran = false
        await old.run { ran = true }.value
        #expect(!ran)
    }

    @Test func realFailureStaysAFailureWhileTheSessionLives() async {
        let session = PlaybackEngine().session
        await #expect(throws: URLError.self) { try await session.wait { throw URLError(.timedOut) } }
        session.end()
        await #expect(throws: CancellationError.self) { try await session.wait { 1 } }
    }

    @Test func reinstallKeepsTheSameItem() {
        let engine = PlaybackEngine()
        let item = AVPlayerItem(asset: AVMutableComposition())
        engine.install(item)
        engine.reinstall(item)
        #expect(engine.player.currentItem === item)
        engine.install(nil)
        #expect(engine.player.currentItem == nil)
    }
}
