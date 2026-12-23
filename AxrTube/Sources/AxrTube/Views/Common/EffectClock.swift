#if os(iOS)
import MetalKit

/// Часы одного эффекта. Просят у экрана ровно 120 кадров: из диапазона iPhone со временем выбирал нижнюю границу.
/// Собственные часы `MTKView` задать так жёстко нельзя.
@MainActor
final class EffectClock: NSObject {
    private weak var view: MTKView?
    private var link: CADisplayLink?
    /// Сколько кадров в секунду сейчас даёт сам экран.
    private(set) var granted = EffectFrames.perSecond

    var isRunning: Bool { link != nil }

    static var range: CAFrameRateRange {
        let rate = Float(EffectFrames.perSecond)
        return CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    func start(_ view: MTKView) {
        guard link == nil else { return }
        self.view = view
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = Self.range
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Часы держат эффект в памяти, поэтому их надо остановить, когда он уходит с экрана.
    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let view else { return stop() }
        let interval = link.targetTimestamp - link.timestamp
        if interval > 0 { granted = Int((1 / interval).rounded()) }
        view.draw()
    }
}
#endif
