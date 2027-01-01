#if os(iOS)
import MetalKit

/// Рисует комнату кадр за кадром: камера, глубина и звук ролика.
@MainActor
final class RoomPainter: NSObject, EffectPainter {
    private let driver: WaveformFrameDriver
    private let camera: RoomCamera
    private(set) var renderer: RoomRenderer?
    private var fog = FogState(), room = RoomState()
    private var isPlaying = false, isVisible = true, calm = false, hasDepth = false
    private var lastFrame: CFTimeInterval = 0, drawn = 0
    private let clock = EffectClock()
    private let watch = EffectWatch("room")
    private var sharpness = EffectSharpness("room", lowest: 1.5)
    private var failed: () -> Void = {}
    private var touched = CGPoint.zero

    init(driver: WaveformFrameDriver, camera: RoomCamera) { (self.driver, self.camera) = (driver, camera) }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        self.failed = failed
        let press = UILongPressGestureRecognizer(target: self, action: #selector(finger(_:)))
        press.minimumPressDuration = 0
        view.addGestureRecognizer(press)
        (view as? EffectView)?.onPlaced = { [weak self, weak view] in if let self, let view { wake(view) } }
        Task { [weak self, weak view] in
            guard let device = view?.device, let ready = try? await RoomRenderer(device: device) else { return failed() }
            guard let self, let view else { return }
            renderer = ready
            wake(view)
        }
    }

    func show(_ view: MTKView, isPlaying: Bool, isVisible: Bool, calm: Bool) {
        (self.isPlaying, self.isVisible, self.calm) = (isPlaying, isVisible, calm)
        wake(view)
    }

    func feel(_ near: [Float16]) {
        hasDepth = true
        renderer?.feel(near, at: CACurrentMediaTime())
    }

    /// Нейросети больше нет или камера другая: рельеф снова даёт яркость.
    func forget() { hasDepth = false }

    func stop() { clock.stop(); watch.stop() }

    @objc private func finger(_ press: UILongPressGestureRecognizer) {
        guard let view = press.view, view.bounds.width > 1 else { return }
        let place = press.location(in: view)
        switch press.state {
        case .began: touched = place
        case .changed:
            room.drag(SIMD2(Float((place.x - touched.x) / view.bounds.width), Float((place.y - touched.y) / view.bounds.width)))
        default: room.drag(nil)
        }
    }

    private func wake(_ view: MTKView) {
        watch.expect(isVisible, isPlaced: { [weak view] in view.map(EffectClock.isPlaced) ?? false }, state: { [weak self] in
            "художник \(self?.renderer == nil ? "не готов" : "готов"), часы \(self?.clock.isRunning == true ? "идут" : "стоят")"
        }, stuck: { [weak self] in self?.failed() })
        guard renderer != nil, isVisible else { return clock.stop() }
        if !clock.isRunning { lastFrame = 0; sharpness.pause() }
        clock.start(view, painter: self)
    }

    func paint(_ view: MTKView, on drawable: any CAMetalDrawable, at now: CFTimeInterval) {
        guard let renderer, isVisible else { return }
        let began = CACurrentMediaTime(), texture = drawable.texture, step = lastFrame > 0 ? now - lastFrame : 0
        lastFrame = now
        if let frame = camera.frame, frame.number != drawn {
            drawn = frame.number
            renderer.see(frame.picture)
        }
        fog.advance(by: step, bars: driver.displayedSamples, wave: driver.waveform, bands: driver.bands, isPlaying: isPlaying, calm: calm)
        room.advance(by: step, level: fog.level, hit: fog.hit, hasDepth: hasDepth, calm: calm)
        sharpness.watch(view, at: now, granted: clock.granted, itemID: "")
        renderer.draw(room, voice: fog, palette: .matrix, size: SIMD2(Float(texture.width), Float(texture.height)),
                      scale: Float(view.contentScaleFactor), at: began, into: EffectClock.pass(drawable, FogPalette.matrix.backdrop)) {
            watch.painted()
            sharpness.cost.present(drawable, with: $0)
        }
        sharpness.cost.prepared(since: began)
    }
}
#endif
