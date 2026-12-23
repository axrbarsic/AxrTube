#if os(iOS)
import MetalKit

/// Следит за кадрами одного эффекта: пишет их число в журнал и убавляет чёткость, если телефон не успевает.
@MainActor
struct EffectSharpness {
    let name: String
    let lowest: CGFloat
    private var meter = FrameMeter()

    init(_ name: String, lowest: CGFloat) { (self.name, self.lowest) = (name, lowest) }

    mutating func pause() { meter.pause() }

    mutating func watch(_ view: MTKView, at now: CFTimeInterval, itemID: String) {
        guard let rate = meter.tick(at: now) else { return }
        // Энергосбережение само держит экран на 60: мутная картинка тут не поможет.
        let isCapped = ProcessInfo.processInfo.isLowPowerModeEnabled
        let isLowered = meter.isSlow && !isCapped && view.contentScaleFactor > lowest
        guard isLowered || !meter.isReported else { return }
        if isLowered { view.contentScaleFactor = max(lowest, view.contentScaleFactor - 0.5); meter.pause() }
        meter.markReported()
        let state = "\(name) \(rate) fps scale=\(view.contentScaleFactor) screen=\(view.window?.screen.maximumFramesPerSecond ?? 0)"
            + " saver=\(isCapped) heat=\(ProcessInfo.processInfo.thermalState.rawValue)"
        AudioDiagnostics.shared.record(source: "effects", event: "effects.frames", decision: state, itemID: itemID)
    }
}
#endif
