import Foundation
import Testing
@testable import AxrTube

@Suite("Сторож живых картинок") @MainActor struct EffectWatchTests {
    @MainActor final class Case {
        let watch = EffectWatch("test", patience: .milliseconds(20))
        var stuck = 0, isPlaced = true

        func show(_ isVisible: Bool = true) {
            watch.expect(isVisible, isPlaced: { self.isPlaced }, state: { "проверка" }, stuck: { self.stuck += 1 })
        }

        /// Срабатывания ждём сколько нужно: под нагрузкой сторож просыпается позже.
        func waitUntilStuck() async {
            for _ in 0..<500 where stuck == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        }

        func settle() async { try? await Task.sleep(for: .milliseconds(200)) }
    }

    @Test func emptyWindowIsReportedOnce() async {
        let c = Case()
        c.show(); c.show()
        await c.waitUntilStuck()
        await c.settle()
        #expect(c.stuck == 1)
    }

    @Test func firstFrameCalmsTheWatch() async {
        let c = Case()
        c.show()
        c.watch.painted()
        await c.settle()
        #expect(c.stuck == 0)
    }

    /// После возвращения на экран кадр снова обязан появиться.
    @Test func returningToScreenIsCheckedAgain() async {
        let c = Case()
        c.show()
        c.watch.painted()
        c.show(false); c.show()
        await c.waitUntilStuck()
        await c.settle()
        #expect(c.stuck == 1)
    }

    @Test func hiddenOffscreenAndRemovedWindowsAreNotStuck() async {
        let hidden = Case(), off = Case(), removed = Case()
        hidden.show(); hidden.show(false)
        off.isPlaced = false; off.show()
        removed.show(); removed.watch.stop()
        await hidden.settle()
        #expect(hidden.stuck + off.stuck + removed.stuck == 0)
        off.isPlaced = true
        await off.waitUntilStuck()
        #expect(off.stuck == 1)
    }
}
