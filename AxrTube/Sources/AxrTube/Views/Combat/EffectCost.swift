#if os(iOS)
import Metal
import os
import QuartzCore

/// Во что обходится один кадр эффекта: сколько его готовит процессор, ждёт экран и рисует видеочип.
/// Без этих чисел не понять, почему упала частота. Здесь же очередь кадров к экрану.
final class EffectCost: Sendable {
    private struct Spent { var chip = 0.0, main = 0.0, wait = 0.0 }

    private let spent = OSAllocatedUnfairLock(initialState: Spent())
    private let queue = OSAllocatedUnfairLock(initialState: FrameQueue())

    /// В журнал: миллисекунды, сглаженные за последние кадры, и число пропусков.
    var summary: String {
        let now = spent.withLock { $0 }
        return String(format: "chip=%.2f main=%.2f wait=%.2f skip=%d", now.chip * 1000, now.main * 1000, now.wait * 1000,
                      queue.withLock { $0.skipped })
    }

    func hasRoom(at now: CFTimeInterval) -> Bool { queue.withLock { $0.hasRoom(at: now) } }

    /// Отправляет готовый кадр на экран.
    func present(_ drawable: any MTLDrawable, with buffer: any MTLCommandBuffer) {
        let number = queue.withLock { $0.send(at: CACurrentMediaTime()) }
        drawable.addPresentedHandler { [queue] _ in queue.withLock { $0.shown(number) } }
        buffer.addCompletedHandler { [spent] done in
            let time = done.gpuEndTime - done.gpuStartTime
            spent.withLock { $0.chip += (time - $0.chip) * 0.05 }
        }
        buffer.present(drawable)
    }

    /// - Parameter wait: сколько из этого времени ушло на ожидание места у экрана.
    func prepared(since start: CFTimeInterval, wait: CFTimeInterval) {
        let main = CACurrentMediaTime() - start - wait
        spent.withLock {
            $0.main += (main - $0.main) * 0.05
            $0.wait += (wait - $0.wait) * 0.05
        }
    }
}
#endif
