#if os(iOS)
import MetalKit
import AxrTubeCore

/// Ведёт «Монолит» на экране: слушает голос, заранее набирает экраны текста и сменяет их вовремя.
@MainActor
final class WallPainter: NSObject, EffectPainter {
    /// Короче и ближе этого касание считается нажатием на слово.
    private static let tapTime = 0.3, tapReach: CGFloat = 10

    var jump: (TimeInterval) -> Void = { _ in }
    var pinch: (Bool) -> Void = { _ in }
    var time: () -> TimeInterval = { 0 }

    private let driver = WaveformFrameDriver()
    private var renderer: WallRenderer?
    private var wall = WallState(), fog = FogState()
    private var palette = FogPalette.dark
    private var transcript = SpokenTranscript(cues: [])
    private var voice: SheetScope.Voice?
    private var corner = CGSize.zero
    private var plan: WallPlan?
    private var needsPlan = false
    private var composing: Task<Void, Never>?, inking: Task<Void, Never>?
    private var lastFrame: CFTimeInterval = 0
    private let clock = EffectClock()
    private let watch = EffectWatch("wall")
    private var failed: () -> Void = {}
    private var sharpness = EffectSharpness("wall", lowest: 1.5)
    private var pressed: (point: CGPoint, time: TimeInterval)?

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        self.failed = failed
        (view as? EffectView)?.onPlaced = { [weak self, weak view] in if let self, let view { wake(view) } }
        Task { [weak self, weak view] in
            // Окно уже убрали: это не отказ видеочипа.
            guard view != nil else { return }
            guard let device = view?.device else { return failed() }
            do {
                let ready = try await WallRenderer(device: device)
                guard let self, let view else { return }
                renderer = ready
                wake(view)
            } catch {
                AudioDiagnostics.shared.record(source: "effects", event: "effects.unavailable", decision: "wall \(error)", itemID: "")
                failed()
            }
        }
    }

    func stop() {
        driver.stop()
        clock.stop()
        watch.stop()
        composing?.cancel()
        inking?.cancel()
    }

    func show(_ view: MTKView, transcript: SpokenTranscript, voice: SheetScope.Voice, corner: CGSize, palette: FogPalette) {
        if transcript != self.transcript { (self.transcript, needsPlan) = (transcript, true) }
        (self.voice, self.corner, self.palette) = (voice, corner, palette)
        view.clearColor = palette.backdrop
        driver.synchronize(videoID: voice.videoID, time: voice.time, duration: voice.duration,
                           running: voice.isPlaying && voice.isVisible, reduceMotion: false)
        wake(view)
    }

    private func wake(_ view: MTKView) {
        watch.expect(voice?.isVisible == true, isPlaced: { [weak view] in view.map(EffectClock.isPlaced) ?? false }, state: { [weak self] in
            "художник \(self?.renderer == nil ? "не готов" : "готов"), часы \(self?.clock.isRunning == true ? "идут" : "стоят")"
        }, stuck: { [weak self] in self?.failed() })
        // В фоне рисовать нельзя.
        guard renderer != nil, voice?.isVisible == true else { return clock.stop() }
        if !clock.isRunning { lastFrame = 0; sharpness.pause() }
        clock.start(view, painter: self)
    }

    // MARK: Палец

    @objc func finger(_ press: UILongPressGestureRecognizer) {
        guard let view = press.view as? MTKView else { return }
        let point = press.location(in: view), now = CACurrentMediaTime()
        switch press.state {
        case .began:
            pressed = (point, now)
            wall.touch(point)
            wake(view)
        case .changed:
            wall.touch(point)
        case .ended:
            wall.touch(nil)
            if let pressed, now - pressed.time < Self.tapTime,
               hypot(point.x - pressed.point.x, point.y - pressed.point.y) < Self.tapReach { seek(to: point) }
        default:
            wall.touch(nil)
        }
    }

    /// Разводят или сводят пальцы: срабатывает один раз за жест.
    @objc func pinched(_ spread: UIPinchGestureRecognizer) {
        guard spread.state == .changed, spread.scale > 1.3 || spread.scale < 0.75 else { return }
        let opens = spread.scale > 1
        spread.state = .cancelled
        pressed = nil
        pinch(opens)
    }

    // MARK: Текст

    private func follow(_ size: CGSize, scale: CGFloat) {
        let area = WallPlan.Area(size: size, corner: corner), time = time()
        if needsPlan || plan?.area != area { compose(area, at: time, scale: scale) }
        guard let plan, let renderer, plan.pages.indices.contains(wall.page) else { return }
        let page = plan.page(at: time)
        // Новый экран въезжает, только когда уже набран, а прежний успел уйти.
        let next = renderer.has(page) && wall.leaving == nil ? page : wall.page
        wall.say(plan.word(at: time), page: next)
        let near = [page, page + 1].filter(plan.pages.indices.contains)
        renderer.keep(Set(near + [wall.page, wall.leaving ?? wall.page]))
        if let missing = near.first(where: { !renderer.has($0) }) { draw(missing, of: plan, scale: scale) }
    }

    /// Раскладка всего ролика идёт в стороне. Прежний текст стоит на экране, пока новый не готов.
    private func compose(_ area: WallPlan.Area, at time: TimeInterval, scale: CGFloat) {
        guard composing == nil else { return }
        needsPlan = false
        let transcript = transcript
        composing = Task { [weak self] in
            let (plan, page, ink) = await Task.detached(priority: .userInitiated) {
                let plan = WallPlan(transcript, area: area), page = plan.page(at: time)
                return (plan, page, plan.pages.indices.contains(page) ? WallInk(plan.pages[page], of: plan, scale: scale) : nil)
            }.value
            guard let self, !Task.isCancelled else { return }
            composing = nil
            inking?.cancel()
            inking = nil
            renderer?.keep([])
            self.plan = plan
            wall.open(page: page)
            if let ink { renderer?.show(ink, as: page) }
        }
    }

    private func draw(_ page: Int, of plan: WallPlan, scale: CGFloat) {
        guard inking == nil, composing == nil else { return }
        inking = Task { [weak self] in
            let ink = await Task.detached(priority: .userInitiated) { WallInk(plan.pages[page], of: plan, scale: scale) }.value
            guard let self, !Task.isCancelled else { return }
            inking = nil
            if let ink { renderer?.show(ink, as: page) }
        }
    }

    private func seek(to point: CGPoint) {
        guard let plan, plan.pages.indices.contains(wall.page), wall.leaving == nil,
              let near = wall.cells(wall.page, of: plan).enumerated().min(by: { Self.gap($0.element.place, point) < Self.gap($1.element.place, point) })
        else { return }
        jump(plan.words[plan.pages[wall.page].words.lowerBound + near.offset].start)
    }

    private static func gap(_ place: CGRect, _ point: CGPoint) -> CGFloat {
        hypot(max(place.minX - point.x, 0, point.x - place.maxX), max(place.minY - point.y, 0, point.y - place.maxY))
    }

    // MARK: Кадр

    func paint(_ view: MTKView, on drawable: any CAMetalDrawable, at now: CFTimeInterval) {
        guard let renderer, let voice, voice.isVisible else { return }
        let began = CACurrentMediaTime(), elapsed = lastFrame > 0 ? now - lastFrame : 0
        follow(view.bounds.size, scale: view.traitCollection.displayScale)
        guard let plan else { return }
        lastFrame = now
        sharpness.watch(view, at: now, granted: clock.granted, itemID: voice.videoID)
        fog.advance(by: elapsed, bars: driver.displayedSamples, wave: driver.waveform, isPlaying: voice.isPlaying, calm: false)
        wall.advance(by: elapsed, swing: fog.swing)
        renderer.draw(wall, plan: plan, voice: fog, palette: palette,
                      into: EffectClock.pass(drawable, palette.backdrop)) { watch.painted(); sharpness.cost.present(drawable, with: $0) }
        sharpness.cost.prepared(since: began)
        // Успокоилось: последний кадр остаётся на экране, заряд больше не тратится.
        if !voice.isPlaying, fog.isSettled, wall.isSettled, composing == nil, inking == nil { clock.stop() }
    }
}

extension WallPainter: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        one.view === other.view
    }
}
#endif
