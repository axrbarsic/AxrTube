#if os(iOS)
import MetalKit
import AxrTubeCore

/// Ведёт полотно на экране: слушает голос, набирает текст кусками и решает, когда можно не рисовать.
@MainActor
final class SheetPainter: NSObject, EffectPainter, UIGestureRecognizerDelegate {
    /// Короче и ближе этого касание считается нажатием на фразу.
    private static let tapTime = 0.3, tapReach: CGFloat = 10

    var jump: (SpokenLine) -> Void = { _ in }
    var pinch: (Bool) -> Void = { _ in }

    private let style: SheetStyle

    private let driver = WaveformFrameDriver()
    private var renderer: SheetRenderer?
    private var sheet = SheetState(), fog = FogState()
    private var page: SheetPage?
    private var palette = FogPalette.dark
    private var transcript = SpokenTranscript(cues: [])
    private var line: Int?, word: Int?
    private var voice: SheetScope.Voice?
    private var needsPage = false
    private var typesetting: Task<Void, Never>?
    private var lastFrame: CFTimeInterval = 0
    private let clock = EffectClock()
    private let watch = EffectWatch("sheet")
    private var failed: () -> Void = {}
    private var sharpness = EffectSharpness("sheet", lowest: 1.5)
    private var pressed: (point: CGPoint, time: TimeInterval)?

    init(style: SheetStyle) { self.style = style }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        self.failed = failed
        (view as? EffectView)?.onPlaced = { [weak self, weak view] in if let self, let view { wake(view) } }
        Task { [weak self, weak view, sheetStyle = style] in
            // Окно уже убрали: это не отказ видеочипа.
            guard view != nil else { return }
            guard let device = view?.device else { return failed() }
            do {
                let ready = try await SheetRenderer(device: device, style: sheetStyle)
                guard let self, let view else { return }
                renderer = ready
                wake(view)
            } catch {
                AudioDiagnostics.shared.record(source: "effects", event: "effects.unavailable", decision: "sheet \(error)", itemID: "")
                failed()
            }
        }
    }

    func stop() {
        driver.stop()
        clock.stop()
        watch.stop()
        typesetting?.cancel()
    }

    func show(_ view: MTKView, transcript: SpokenTranscript, line: Int?, word: Int?, voice: SheetScope.Voice, palette: FogPalette) {
        if transcript != self.transcript { (self.transcript, needsPage) = (transcript, true) }
        (self.line, self.word, self.voice, self.palette) = (line, word, voice, palette)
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
        let shouldRun = renderer != nil && voice?.isVisible == true
        guard shouldRun else { return clock.stop() }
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
            sheet.touch(point)
            wake(view)
        case .changed:
            sheet.move(to: point)
        case .ended:
            sheet.release()
            if let pressed, now - pressed.time < Self.tapTime,
               hypot(point.x - pressed.point.x, point.y - pressed.point.y) < Self.tapReach { seek(to: point) }
        default:
            sheet.release()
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

    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        one.view === other.view
    }

    private func seek(to point: CGPoint) {
        guard let line = page?.line(at: point.y + CGFloat(sheet.scroll)), transcript.lines.indices.contains(line) else { return }
        jump(transcript.lines[line])
    }

    // MARK: Текст

    /// Держит звучащее слово в набранном куске. Соседний кусок подменяется незаметно, далёкий открывается сразу.
    private func follow(_ size: CGSize, scale: CGFloat) {
        let line = min(line ?? 0, transcript.lines.count - 1)
        guard line >= 0 else { return }
        if needsPage || page?.size.width != size.width || page?.covers(line, of: transcript.lines.count) != true {
            typeset(around: line, size, scale: scale)
        }
        guard let place = page?.place(line: line, word: word ?? 0) else { return }
        sheet.say(place, level: fog.level, isSpoken: self.line != nil && word != nil, height: size.height)
    }

    /// Набор занимает почти целый кадр, поэтому идёт в стороне, а полотно тем временем движется.
    private func typeset(around line: Int, _ size: CGSize, scale: CGFloat) {
        guard typesetting == nil else { return }
        needsPage = false
        let transcript = transcript, style = style
        typesetting = Task { [weak self] in
            let fresh = await Task.detached(priority: .userInitiated) {
                SheetPage(transcript, around: line, width: size.width, scale: scale, style: style)
            }.value
            guard let self, !Task.isCancelled else { return }
            typesetting = nil
            if let fresh { put(fresh, line: line, height: size.height) }
        }
    }

    private func put(_ fresh: SheetPage, line: Int, height: CGFloat) {
        let old = page?.size.width == fresh.size.width ? page?.place(line: line, word: 0) : nil
        page = fresh
        renderer?.show(fresh)
        guard let place = fresh.place(line: line, word: 0) else { return }
        if let old { sheet.shift(by: place.minY - old.minY) } else { sheet.jump(to: place, height: height) }
    }

    // MARK: Кадр

    func paint(_ view: MTKView, on drawable: any CAMetalDrawable, at now: CFTimeInterval) {
        guard let renderer, let voice, voice.isVisible else { return }
        let began = CACurrentMediaTime(), size = view.bounds.size, elapsed = lastFrame > 0 ? now - lastFrame : 0
        follow(size, scale: view.traitCollection.displayScale)
        lastFrame = now
        sharpness.watch(view, at: now, granted: clock.granted, itemID: voice.videoID)
        fog.advance(by: elapsed, bars: driver.displayedSamples, wave: driver.waveform, isPlaying: voice.isPlaying, calm: false)
        sheet.advance(by: elapsed, swing: fog.swing, height: size.height)
        renderer.draw(sheet, voice: fog, palette: palette, size: SIMD2(Float(size.width), Float(size.height)),
                      into: EffectClock.pass(drawable, palette.backdrop)) { watch.painted(); sharpness.cost.present(drawable, with: $0) }
        sharpness.cost.prepared(since: began)
        sheet.spendKnock()
        // Успокоилось: последний кадр остаётся на экране, заряд больше не тратится.
        if !voice.isPlaying, fog.isSettled, sheet.isSettled, typesetting == nil { clock.stop() }
    }
}
#endif
