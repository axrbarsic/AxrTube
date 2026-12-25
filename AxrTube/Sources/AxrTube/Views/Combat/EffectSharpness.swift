#if os(iOS)
import MetalKit

/// Следит за кадрами одного эффекта: пишет их число в журнал и убавляет чёткость, если телефон не успевает.
/// Не прибавилось кадров — значит, дело не в картинке: чёткость возвращается.
@MainActor
struct EffectSharpness {
    let name: String
    let lowest: CGFloat
    let cost = EffectCost()
    /// Счётчик кадров на экране: каждый замер, а не только перемены.
    static var onMeasured: ((_ name: String, _ rate: Int, _ granted: Int, _ scale: CGFloat) -> Void)?
    private var meter = FrameMeter()
    private var reported = 0, reportedShown = 0
    /// Чёткость и частота до первого снижения.
    private var before: (scale: CGFloat, rate: Int)?
    private var isUseless = false

    init(_ name: String, lowest: CGFloat) { (self.name, self.lowest) = (name, lowest) }

    mutating func pause() { meter.pause() }

    mutating func watch(_ view: MTKView, at now: CFTimeInterval, granted: Int, itemID: String) {
        guard let rate = meter.tick(at: now, granted: granted) else { return }
        let shown = cost.shownRate(at: now)
        Self.onMeasured?(name, rate, granted, view.contentScaleFactor)
        if meter.isSlow, let before, rate <= before.rate + 5 {
            view.contentScaleFactor = before.scale
            (self.before, isUseless) = (nil, true)
        }
        let isLowered = meter.isSlow && !isUseless && view.contentScaleFactor > lowest
        // В журнал идёт первый замер и каждая перемена частоты.
        guard isLowered || abs(rate - reported) > 6 || abs(shown - reportedShown) > 6 else { return }
        if isLowered {
            if before == nil { before = (view.contentScaleFactor, rate) }
            view.contentScaleFactor = max(lowest, view.contentScaleFactor - 0.5)
            meter.pause()
        }
        (reported, reportedShown) = (rate, shown)
        let state = "\(name) \(rate) fps of \(granted) shown=\(shown) scale=\(view.contentScaleFactor) screen=\(view.window?.screen.maximumFramesPerSecond ?? 0)"
            + " \(cost.summary) saver=\(ProcessInfo.processInfo.isLowPowerModeEnabled) heat=\(ProcessInfo.processInfo.thermalState.rawValue)"
        AudioDiagnostics.shared.record(source: "effects", event: "effects.frames", decision: state, itemID: itemID)
    }
}
#endif
