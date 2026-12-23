#if os(iOS)
import MetalKit

/// Следит за кадрами одного эффекта: пишет их число в журнал и убавляет чёткость, если телефон не успевает.
@MainActor
struct EffectSharpness {
    let name: String
    let lowest: CGFloat
    private var meter = FrameMeter()
    private var reported = 0

    init(_ name: String, lowest: CGFloat) { (self.name, self.lowest) = (name, lowest) }

    mutating func pause() { meter.pause() }

    mutating func watch(_ view: MTKView, at now: CFTimeInterval, granted: Int, itemID: String) {
        guard let rate = meter.tick(at: now, granted: granted) else { return }
        let isLowered = meter.isSlow && view.contentScaleFactor > lowest
        // В журнал идёт первый замер и каждая перемена частоты.
        guard isLowered || abs(rate - reported) > 6 else { return }
        if isLowered { view.contentScaleFactor = max(lowest, view.contentScaleFactor - 0.5); meter.pause() }
        reported = rate
        let state = "\(name) \(rate) fps of \(granted) scale=\(view.contentScaleFactor) screen=\(view.window?.screen.maximumFramesPerSecond ?? 0)"
            + " saver=\(ProcessInfo.processInfo.isLowPowerModeEnabled) heat=\(ProcessInfo.processInfo.thermalState.rawValue)"
        AudioDiagnostics.shared.record(source: "effects", event: "effects.frames", decision: state, itemID: itemID)
    }
}
#endif
