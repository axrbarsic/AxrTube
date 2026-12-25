#if os(iOS)
import MetalKit
import AxrTubeCore

/// Ведёт «Море слов» на экране: слушает голос, заранее раскладывает фразы на искры и поднимает их вовремя.
@MainActor
final class SeaPainter: NSObject, EffectPainter {
    /// Короче и ближе этого касание считается нажатием на фразу.
    private static let tapTime = 0.3, tapReach: CGFloat = 10

    var jump: (SpokenLine) -> Void = { _ in }
    var pinch: (Bool) -> Void = { _ in }
    var time: () -> TimeInterval = { 0 }

    private let driver = WaveformFrameDriver()
    private var renderer: SeaRenderer?
    private var sea = SeaState(), fog = FogState()
    private var palette = FogPalette.dark
    private var transcript = SpokenTranscript(cues: [])
    private var voice: SheetScope.Voice?
    /// Поднятая фраза и разложенные заранее.
    private var raised: Int?, ready: [Int: SeaText] = [:]
    private var scene: SeaScene?
    private var preparing: Task<Void, Never>?
    private var lastFrame: CFTimeInterval = 0
    private let clock = EffectClock()
    private let watch = EffectWatch("sea")
    private var failed: () -> Void = {}
    private var sharpness = EffectSharpness("sea", lowest: 1.5)
    private var pressed: (point: CGPoint, time: TimeInterval)?

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        self.failed = failed
        (view as? EffectView)?.onPlaced = { [weak self, weak view] in if let self, let view { wake(view) } }
        Task { [weak self, weak view] in
            // Окно уже убрали: это не отказ видеочипа.
            guard view != nil else { return }
            guard let device = view?.device else { return failed() }
            do {
                let ready = try await SeaRenderer(device: device)
                guard let self, let view else { return }
                renderer = ready
                wake(view)
            } catch {
                AudioDiagnostics.shared.record(source: "effects", event: "effects.unavailable", decision: "sea \(error)", itemID: "")
                failed()
            }
        }
    }

    func stop() {
        driver.stop()
        clock.stop()
        watch.stop()
        preparing?.cancel()
    }

    func show(_ view: MTKView, transcript: SpokenTranscript, voice: SheetScope.Voice, palette: FogPalette) {
        if transcript != self.transcript { sea.scatter(); (self.transcript, raised) = (transcript, nil); forget() }
        (self.voice, self.palette) = (voice, palette)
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
            sea.touch(at: point)
            wake(view)
        case .changed:
            sea.touch(at: point)
        case .ended:
            sea.release()
            if let pressed, now - pressed.time < Self.tapTime, let said = raised ?? transcript.line(at: time()), transcript.lines.indices.contains(said),
               hypot(point.x - pressed.point.x, point.y - pressed.point.y) < Self.tapReach { jump(transcript.lines[said]) }
        default:
            sea.release()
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

    // MARK: Фразы

    private func follow(_ size: CGSize) {
        let place = SeaScene(window: SIMD2(Float(size.width), Float(size.height)))
        if place != scene { (scene, raised) = (place, nil); forget() }
        let time = time(), cue = SeaCue.at(time, in: transcript.lines)
        if let now = cue.line {
            if raised != now, let text = ready[now], let renderer {
                renderer.show(text, as: sea.raise())
                raised = now
            }
            if raised == now { sea.say(cue.word) }
        } else if raised != nil {
            sea.scatter()
            raised = nil
        }
        let near = cue.line ?? transcript.line(at: time).map { $0 + 1 } ?? 0
        ready = ready.filter { (near...near + 1).contains($0.key) }
        prepare([near, near + 1], place)
    }

    /// Раскладка на искры долгая, поэтому идёт в стороне и на фразу вперёд.
    private func prepare(_ lines: [Int], _ place: SeaScene) {
        guard preparing == nil, let next = lines.first(where: { ready[$0] == nil && $0 != raised && transcript.lines.indices.contains($0) }) else { return }
        let spoken = transcript.lines[next]
        preparing = Task { [weak self] in
            let text = await Task.detached(priority: .userInitiated) { SeaText(spoken, scene: place) }.value
            guard let self, !Task.isCancelled else { return }
            preparing = nil
            ready[next] = text
            // Пустую фразу показывать нечем: считается показанной, чтобы не раскладывать её снова и снова.
            if text == nil { sea.scatter(); raised = next }
        }
    }

    private func forget() {
        preparing?.cancel()
        (preparing, ready) = (nil, [:])
    }

    // MARK: Кадр

    func paint(_ view: MTKView, on drawable: any CAMetalDrawable, at now: CFTimeInterval) {
        guard let renderer, let voice, voice.isVisible else { return }
        let began = CACurrentMediaTime(), elapsed = lastFrame > 0 ? now - lastFrame : 0
        follow(view.bounds.size)
        guard let scene else { return }
        lastFrame = now
        sharpness.watch(view, at: now, granted: clock.granted, itemID: voice.videoID)
        fog.advance(by: elapsed, bars: driver.displayedSamples, wave: driver.waveform, bands: driver.bands, isPlaying: voice.isPlaying, calm: false)
        sea.advance(by: elapsed)
        renderer.draw(sea, voice: fog, palette: palette, scene: scene, pixels: SIMD2(drawable.texture.width, drawable.texture.height),
                      into: EffectClock.pass(drawable, palette.backdrop)) { watch.painted(); sharpness.cost.present(drawable, with: $0) }
        sharpness.cost.prepared(since: began)
        // Успокоилось: последний кадр остаётся на экране, заряд больше не тратится.
        if !voice.isPlaying, fog.isSettled, sea.isSettled, preparing == nil { clock.stop() }
    }
}

extension SeaPainter: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        one.view === other.view
    }
}
#endif
