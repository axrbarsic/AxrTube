#if os(iOS)
import MetalKit

/// Рисует кадр эффекта на выданном экраном месте.
@MainActor
protocol EffectPainter: AnyObject {
    /// - Parameter now: когда этот кадр окажется на экране.
    func paint(_ view: MTKView, on drawable: any CAMetalDrawable, at now: CFTimeInterval)
}

/// Часы одного эффекта: ровно 120 кадров в секунду. Место под кадр выдаёт сам экран и заранее.
/// С обычными часами приложение ждало свободного места до 9 мс на каждом кадре, и 120 превращались в 80.
@MainActor
final class EffectClock: NSObject {
    private weak var view: MTKView?
    private weak var painter: (any EffectPainter)?
    private var link: CAMetalDisplayLink?
    private var lastShown: CFTimeInterval = 0
    /// Сколько кадров в секунду сейчас даёт сам экран.
    private(set) var granted = EffectFrames.perSecond

    /// Кому сообщить о первом показанном кадре окна.
    private static let newcomers = NSMapTable<MTKView, FirstPaint>.weakToStrongObjects()

    static func onFirstPaint(_ view: MTKView, _ act: @escaping () -> Void) { newcomers.setObject(FirstPaint(act), forKey: view) }

    var isRunning: Bool { link != nil }

    static var range: CAFrameRateRange {
        let rate = Float(EffectFrames.perSecond)
        return CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    /// Окно для эффекта: кадрами управляют часы, а не оно само.
    static func view(scale: CGFloat) -> MTKView {
        let view = EffectView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = FogRenderer.pixelFormat
        view.contentScaleFactor = scale
        view.autoResizeDrawable = false
        view.enableSetNeedsDisplay = false
        view.isPaused = true
        return view
    }

    static func pass(_ drawable: any CAMetalDrawable, _ backdrop: MTLClearColor) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = backdrop
        pass.colorAttachments[0].storeAction = .store
        return pass
    }

    func start(_ view: MTKView, painter: any EffectPainter) {
        // Часы, заведённые до появления окна на экране, могут не пойти совсем.
        guard Self.isPlaced(view) else { return stop() }
        guard link == nil, let layer = view.layer as? CAMetalLayer else { return }
        (self.view, self.painter, lastShown) = (view, painter, 0)
        // Без размера экран не выдаст ни одного кадра и часы не пойдут.
        view.drawableSize = Self.pixels(view)
        let link = CAMetalDisplayLink(metalLayer: layer)
        link.preferredFrameRateRange = Self.range
        link.preferredFrameLatency = 2
        link.delegate = self
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Часы держат эффект в памяти, поэтому их надо остановить, когда он уходит с экрана.
    func stop() {
        link?.invalidate()
        link = nil
    }

    static func isPlaced(_ view: MTKView) -> Bool { view.window != nil && view.bounds.width >= 1 && view.bounds.height >= 1 }

    private static func pixels(_ view: MTKView) -> CGSize {
        let scale = view.contentScaleFactor
        return CGSize(width: max((view.bounds.width * scale).rounded(), 16), height: max((view.bounds.height * scale).rounded(), 16))
    }

    private func tick(_ drawable: any CAMetalDrawable, at shown: CFTimeInterval) {
        guard let view, let painter else { return stop() }
        if lastShown > 0, shown > lastShown { granted = Int((1 / (shown - lastShown)).rounded()) }
        lastShown = shown
        let size = Self.pixels(view)
        // Размер сменился: выданное место уже не подходит, следующее придёт нужным.
        guard view.drawableSize == size else { return view.drawableSize = size }
        guard view.bounds.width >= 1, view.bounds.height >= 1 else { return }
        painter.paint(view, on: drawable, at: shown)
        if let first = Self.newcomers.object(forKey: view) {
            Self.newcomers.removeObject(forKey: view)
            first.act()
        }
    }
}

/// Сообщает, когда попало на экран, ушло с него или получило размер.
final class EffectView: MTKView {
    var onPlaced: (() -> Void)?
    private var wasPlaced = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tell()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        tell()
    }

    private func tell() {
        let isPlaced = EffectClock.isPlaced(self)
        guard isPlaced != wasPlaced else { return }
        wasPlaced = isPlaced
        onPlaced?()
    }
}

private final class FirstPaint {
    let act: () -> Void
    init(_ act: @escaping () -> Void) { self.act = act }
}

extension EffectClock: @preconcurrency CAMetalDisplayLinkDelegate {
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        tick(update.drawable, at: update.targetPresentationTimestamp)
    }
}
#endif
