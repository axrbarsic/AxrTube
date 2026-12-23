#if os(iOS)
import Metal
import os
import QuartzCore

/// Во что обходится один кадр эффекта и сколько кадров на самом деле дошло до экрана.
/// Без этих чисел не понять, почему упала частота.
final class EffectCost: Sendable {
    private struct Spent { var chip = 0.0, main = 0.0, shown = 0, since = 0.0 }

    private let spent = OSAllocatedUnfairLock(initialState: Spent())

    /// Миллисекунды, сглаженные за последние кадры.
    var summary: String { spent.withLock { String(format: "chip=%.2f main=%.2f", $0.chip * 1000, $0.main * 1000) } }

    /// Сколько кадров в секунду экран показал с прошлого вопроса.
    func shownRate(at now: CFTimeInterval) -> Int {
        spent.withLock { spent in
            defer { (spent.shown, spent.since) = (0, now) }
            return now > spent.since ? Int((Double(spent.shown) / (now - spent.since)).rounded()) : 0
        }
    }

    /// Отправляет готовый кадр на экран.
    func present(_ drawable: any MTLDrawable, with buffer: any MTLCommandBuffer) {
        drawable.addPresentedHandler { [spent] shown in
            if shown.presentedTime > 0 { spent.withLock { $0.shown += 1 } }
        }
        buffer.addCompletedHandler { [spent] done in
            let time = done.gpuEndTime - done.gpuStartTime
            spent.withLock { $0.chip += (time - $0.chip) * 0.05 }
        }
        buffer.present(drawable)
    }

    func prepared(since start: CFTimeInterval) {
        let main = CACurrentMediaTime() - start
        spent.withLock { $0.main += (main - $0.main) * 0.05 }
    }
}
#endif
