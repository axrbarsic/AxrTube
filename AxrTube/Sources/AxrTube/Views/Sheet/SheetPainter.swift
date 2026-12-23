#if os(iOS)
import MetalKit
import AxrTubeCore

/// Ведёт полотно на экране: слушает голос, набирает текст кусками и решает, когда можно не рисовать.
@MainActor
final class SheetPainter: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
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
    private var sharpness = EffectSharpness("sheet", lowest: 1.5)
    private var pressed: (point: CGPoint, time: TimeInterval)?

    init(style: SheetStyle) { self.style = style }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        Task { [weak self, weak view, sheetStyle = style] in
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
        // В фоне рисовать нельзя.
        let shouldRun = renderer != nil && voice?.isVisible == true
        guard shouldRun else { return clock.stop() }
        if !clock.isRunning { lastFrame = 0; sharpness.pause() }
        clock.start(view)
    }

    // MARK: Палец

    @objc func finger(_ press: UILongPressGestureRecognizer) {
        guard let view = press.view as? MTKView else { return }
        let point = ground(press.location(in: view), in: view), now = CACurrentMediaTime()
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

    /// Ковёр лежит в глубину, поэтому палец касается его не там, где стекла.
    private func ground(_ point: CGPoint, in view: UIView) -> CGPoint {
        guard style.isCarpet, let renderer, view.bounds.height > 0 else { return point }
        return renderer.carpet(in: SIMD2(Float(view.bounds.width), Float(view.bounds.height))).ground(point)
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
        // Ковёр едет непрерывно: к концу строки следующая уже на её месте.
        let lead = style.isCarpet ? style.rowHeight * place.midX / max(size.width, 1) : 0
        sheet.say(place, level: fog.level, lead: lead, isSpoken: self.line != nil && word != nil, rest: style.rest(in: size))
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
            if let fresh { put(fresh, line: line, rest: style.rest(in: size)) }
        }
    }

    private func put(_ fresh: SheetPage, line: Int, rest: CGFloat) {
        let old = page?.size.width == fresh.size.width ? page?.place(line: line, word: 0) : nil
        page = fresh
        renderer?.show(fresh)
        guard let place = fresh.place(line: line, word: 0) else { return }
        if let old { sheet.shift(by: place.minY - old.minY) } else { sheet.jump(to: place, rest: rest) }
    }

    // MARK: Кадр

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let size = view.bounds.size, scale = view.contentScaleFactor
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        guard let renderer, let voice, voice.isVisible, pixels.width >= 1, pixels.height >= 1 else { return }
        if view.drawableSize != pixels { view.drawableSize = pixels }
        follow(size, scale: view.traitCollection.displayScale)
        let now = CACurrentMediaTime()
        guard sharpness.cost.hasRoom(at: now) else { return }
        let elapsed = lastFrame > 0 ? now - lastFrame : 0
        lastFrame = now
        sharpness.watch(view, at: now, granted: clock.granted, itemID: voice.videoID)
        fog.advance(by: elapsed, bars: driver.displayedSamples, wave: driver.waveform, bands: driver.bands, isPlaying: voice.isPlaying, calm: false)
        sheet.advance(by: elapsed, swing: fog.swing, rest: style.rest(in: size))
        let asked = CACurrentMediaTime()
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        let wait = CACurrentMediaTime() - asked
        renderer.draw(sheet, voice: fog, palette: palette, size: SIMD2(Float(size.width), Float(size.height)), into: pass) {
            sharpness.cost.present(drawable, with: $0)
        }
        sharpness.cost.prepared(since: now, wait: wait)
        sheet.spendKnock()
        // Успокоилось: последний кадр остаётся на экране, заряд больше не тратится.
        if !voice.isPlaying, fog.isSettled, sheet.isSettled, typesetting == nil { clock.stop() }
    }
}
#endif
