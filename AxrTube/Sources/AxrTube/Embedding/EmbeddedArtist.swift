#if os(iOS)
import MetalKit
import AxrTubeCore

/// Общий вид художника для `EmbeddedEffect`: сами эффекты ничего не знают о Flutter.
@MainActor
protocol EmbeddedArtist: AnyObject {
    var onJump: ((TimeInterval) -> Void)? { get set }
    func start(_ view: MTKView, failed: @escaping () -> Void)
    /// Дописывает в сцену то, что художник вычисляет сам.
    func follow(_ scene: inout EmbeddedScene)
    func show(_ scene: EmbeddedScene, on view: MTKView)
    func stop()
}

extension EmbeddedArtist {
    func follow(_ scene: inout EmbeddedScene) {}

    /// Срабатывает в миг касания. Щипок ловит экран, здесь он только отменяет нажатие.
    func listen(_ view: MTKView, _ painter: any UIGestureRecognizerDelegate, finger: Selector, pinch: Selector) {
        let press = UILongPressGestureRecognizer(target: painter, action: finger)
        press.minimumPressDuration = 0
        view.addGestureRecognizer(press)
        let spread = UIPinchGestureRecognizer(target: painter, action: pinch)
        spread.delegate = painter
        view.addGestureRecognizer(spread)
    }
}

final class ScopeArtist: EmbeddedArtist {
    var onJump: ((TimeInterval) -> Void)?
    private let driver = WaveformFrameDriver()
    private let painter: LiveScope.Painter

    init(_ kind: LiveScope.Kind) { painter = LiveScope.Painter(kind, driver: driver) }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        view.isUserInteractionEnabled = false
        painter.start(view, failed: failed)
    }

    func follow(_ scene: inout EmbeddedScene) { scene.hasSound = driver.hasEnvelope }

    func show(_ scene: EmbeddedScene, on view: MTKView) {
        driver.synchronize(videoID: scene.videoID, time: scene.time, duration: scene.duration,
                           running: scene.isPlaying && scene.isVisible, reduceMotion: scene.isCalm)
        painter.show(view, isPlaying: scene.isPlaying && scene.hasSound, isVisible: scene.isVisible, calm: scene.isCalm,
                     palette: scene.palette)
    }

    func stop() {
        driver.stop()
        painter.stop()
    }
}

final class SheetArtist: EmbeddedArtist {
    var onJump: ((TimeInterval) -> Void)?
    private let painter: SheetPainter
    private var lines: [SpokenLine] = []

    init(_ style: SheetStyle, _ player: EmbeddedPlayer) {
        painter = SheetPainter(style: style)
        painter.jump = { [weak self] in self?.jump(to: $0) }
    }

    private func jump(to line: Int) {
        if lines.indices.contains(line) { onJump?(lines[line].start) }
    }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        listen(view, painter, finger: #selector(SheetPainter.finger(_:)), pinch: #selector(SheetPainter.pinched(_:)))
        painter.start(view, failed: failed)
    }

    func follow(_ scene: inout EmbeddedScene) {
        scene.line = scene.transcript.line(at: scene.time)
        scene.word = scene.line.flatMap { scene.transcript.lines[$0].word(at: scene.time) }
    }

    func show(_ scene: EmbeddedScene, on view: MTKView) {
        lines = scene.transcript.lines
        painter.show(view, script: scene.transcript, line: scene.line, word: scene.word, voice: scene.voice, palette: scene.palette)
    }

    func stop() { painter.stop() }
}

/// Собственный код приложения на том же полотне. Перематывать по нему нечего.
final class CodeArtist: EmbeddedArtist {
    var onJump: ((TimeInterval) -> Void)?
    /// Код прочитан с диска: пора показать первую строку, даже если ролик на паузе.
    var onReady: () -> Void = {}
    private let painter: SheetPainter
    private let reader = CodeReader.shared
    private var reading: Task<Void, Never>?

    init(_ style: SheetStyle) { painter = SheetPainter(style: style) }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        listen(view, painter, finger: #selector(SheetPainter.finger(_:)), pinch: #selector(SheetPainter.pinched(_:)))
        painter.start(view, failed: failed)
        Task { [weak self, reader] in
            await reader.prepare()
            if reader.isMissing { failed() } else { self?.onReady() }
        }
    }

    func follow(_ scene: inout EmbeddedScene) {
        if reader.tape != nil { (scene.line, scene.word) = (reader.line, reader.word) }
    }

    func show(_ scene: EmbeddedScene, on view: MTKView) {
        read(scene.isPlaying && scene.isVisible)
        guard let tape = reader.tape else { return }
        painter.show(view, script: tape, line: scene.line, word: scene.word, voice: scene.voice, palette: scene.palette)
    }

    private func read(_ isNeeded: Bool) {
        guard isNeeded != (reading != nil) else { return }
        reading?.cancel()
        reading = isNeeded ? Task { [reader] in await reader.read() } : nil
    }

    func stop() {
        read(false)
        painter.stop()
    }
}

final class SeaArtist: EmbeddedArtist {
    var onJump: ((TimeInterval) -> Void)?
    private let painter = SeaPainter()

    init(_ player: EmbeddedPlayer) {
        painter.time = { [weak player] in player?.time ?? 0 }
        painter.jump = { [weak self] in self?.onJump?($0.start) }
    }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        listen(view, painter, finger: #selector(SeaPainter.finger(_:)), pinch: #selector(SeaPainter.pinched(_:)))
        painter.start(view, failed: failed)
    }

    func show(_ scene: EmbeddedScene, on view: MTKView) {
        painter.show(view, transcript: scene.transcript, voice: scene.voice, palette: scene.palette)
    }

    func stop() { painter.stop() }
}

final class WallArtist: EmbeddedArtist {
    var onJump: ((TimeInterval) -> Void)?
    private let painter = WallPainter()

    init(_ player: EmbeddedPlayer) {
        painter.time = { [weak player] in player?.time ?? 0 }
        painter.jump = { [weak self] in self?.onJump?($0) }
    }

    func start(_ view: MTKView, failed: @escaping () -> Void) {
        listen(view, painter, finger: #selector(WallPainter.finger(_:)), pinch: #selector(WallPainter.pinched(_:)))
        painter.start(view, failed: failed)
    }

    func show(_ scene: EmbeddedScene, on view: MTKView) {
        painter.show(view, transcript: scene.transcript, voice: scene.voice, corner: scene.corner, palette: scene.palette)
    }

    func stop() { painter.stop() }
}
#endif
