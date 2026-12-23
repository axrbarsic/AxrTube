#if os(iOS)
import Metal
import os
import QuartzCore

/// Во что обходится один кадр эффекта: сколько его готовит процессор и сколько рисует видеочип.
/// Без этих двух чисел не понять, почему упала частота.
final class EffectCost: Sendable {
    private let chip = OSAllocatedUnfairLock(initialState: 0.0)
    private let main = OSAllocatedUnfairLock(initialState: 0.0)

    /// В журнал: миллисекунды, сглаженные за последние кадры.
    var summary: String {
        String(format: "chip=%.2f main=%.2f", chip.withLock { $0 } * 1000, main.withLock { $0 } * 1000)
    }

    func follow(_ buffer: any MTLCommandBuffer) {
        buffer.addCompletedHandler { [chip] done in
            let spent = done.gpuEndTime - done.gpuStartTime
            chip.withLock { $0 += (spent - $0) * 0.05 }
        }
    }

    func prepared(since start: CFTimeInterval) {
        let spent = CACurrentMediaTime() - start
        main.withLock { $0 += (spent - $0) * 0.05 }
    }
}
#endif
