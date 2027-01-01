#if os(iOS)
import MetalKit
import AxrTubeCore

private let log = AppLog(category: "effects")

/// Живой осциллограф или стенограмма для экрана Flutter. Рисуют их те же художники, что и в приложении на Swift.
@MainActor
public final class EmbeddedEffect {
    public var view: UIView { place }
    /// Коснулись слова: туда и перемотать.
    public var onJump: ((TimeInterval) -> Void)? {
        didSet { artist.onJump = onJump }
    }
    /// Видеочип отказался: пора показать запасной вид.
    public var onFailed: (() -> Void)?
    /// Комната через камеру: что с ней сейчас.
    public var onRoom: ((_ state: String) -> Void)? {
        didSet { (artist as? RoomArtist)?.onState = { [weak self] in self?.onRoom?($0.rawValue) } }
    }
    /// Имя, под которым эффект отчитывается о кадрах.
    public let meterName: String

    private let artist: any EmbeddedArtist
    private let picture: MTKView
    private let place = EffectPlace()
    private var isStarted = false
    private let began = CACurrentMediaTime()
    private let player: EmbeddedPlayer
    private var scene = EmbeddedScene()
    private var shown: EmbeddedScene?
    private var pulse: Task<Void, Never>?

    /// `nil` — такого эффекта нет.
    public init?(kind: String, player: EmbeddedPlayer) {
        let screen = UIScreen.main.scale, sharpness: CGFloat
        switch kind {
        case "sheet": (artist, meterName, sharpness) = (SheetArtist(.strip, player), "sheet", screen)
        case "sheetStage": (artist, meterName, sharpness) = (SheetArtist(.stage, player), "sheet", screen)
        case "code": (artist, meterName, sharpness) = (CodeArtist(.codeStrip), "sheet", screen)
        case "codeStage": (artist, meterName, sharpness) = (CodeArtist(.codeStage), "sheet", screen)
        case "sea": (artist, meterName, sharpness) = (SeaArtist(player), "sea", screen)
        case "wall": (artist, meterName, sharpness) = (WallArtist(player), "wall", screen)
        case "room": (artist, meterName, sharpness) = (RoomArtist(), "room", min(screen, 2.5))
        default:
            guard let scope = LiveScope.Kind(rawValue: kind == "ridges" ? "waves" : kind) else { return nil }
            (artist, meterName, sharpness) = (ScopeArtist(scope), scope.rawValue, min(scope.sharpest, screen))
        }
        self.player = player
        picture = EffectClock.view(scale: sharpness)
        picture.frame = place.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        place.addSubview(picture)
        place.onChange = { [weak self] in self?.settle() }
        player.add(self)
        (artist as? CodeArtist)?.onReady = { [weak self] in self?.wake() }
    }

    public func show(isPlaying: Bool, isVisible: Bool, isCalm: Bool, theme: String) {
        (scene.isPlaying, scene.isVisible, scene.isCalm) = (isPlaying, isVisible, isCalm)
        scene.palette = theme == "matrix" ? .matrix : theme == "light" ? .light : .dark
        refresh()
        follow()
    }

    /// Часы кадров, запущенные до появления окна на экране, могут не пойти совсем: ждём и окна, и его размера.
    private func settle() {
        if place.isReady, !isStarted {
            isStarted = true
            EffectClock.onFirstPaint(picture) { [meterName, began] in
                log.notice("[effect] \(meterName): первый кадр через \(Int((CACurrentMediaTime() - began) * 1000)) мс")
            }
            artist.start(picture) { [weak self] in self?.onFailed?() }
        }
        refresh()
    }

    /// Каждая фраза — слова и время, когда их произносят.
    public func setPhrases(_ phrases: [(words: [String], starts: [TimeInterval])]) {
        scene.transcript = SpokenTranscript(cues: phrases.compactMap { phrase in
            guard let first = phrase.starts.first, let last = phrase.starts.last, phrase.words.count == phrase.starts.count else { return nil }
            return CaptionCue(startTime: first, endTime: last + 1, text: phrase.words.joined(separator: " "), wordTimes: phrase.starts)
        })
        refresh()
    }

    /// Комната через камеру: где лежит нейросеть глубины и какой камерой смотреть.
    public func setRoom(model: String?, isFront: Bool) {
        (artist as? RoomArtist)?.look(model: model.map { URL(filePath: $0) }, isFront: isFront)
    }

    /// Место кнопок в углу: текст его обходит.
    public func setCorner(_ corner: CGSize) {
        scene.corner = corner
        refresh()
    }

    /// Перерисовать, даже если ничего не изменилось: на паузе картинка спит.
    public func wake() {
        shown = nil
        refresh()
    }

    func refresh() {
        (scene.videoID, scene.time, scene.duration) = (player.videoID ?? "", player.time, player.duration)
        artist.follow(&scene)
        // Окно сняли с экрана: часы встают, а при возвращении заводятся заново.
        var now = scene
        now.isVisible = scene.isVisible && place.isReady
        guard isStarted, now.differs(from: shown) else { return }
        shown = now
        artist.show(now, on: picture)
    }

    /// Слово и наличие звука меняются сами, художник узнаёт о них отсюда.
    private func follow() {
        let isNeeded = scene.isPlaying && scene.isVisible
        guard isNeeded != (pulse != nil) else { return }
        pulse?.cancel()
        pulse = isNeeded ? Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self else { return }
                refresh()
            }
        } : nil
    }

    public func stop() {
        pulse?.cancel()
        place.onChange = nil
        artist.stop()
        picture.removeFromSuperview()
    }
}

/// Место эффекта: сообщает, когда попало на экран и получило размер.
private final class EffectPlace: UIView {
    var onChange: (() -> Void)?
    var isReady: Bool { window != nil && bounds.width >= 1 && bounds.height >= 1 }
    private var wasReady = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tell()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        tell()
    }

    private func tell() {
        guard isReady != wasReady else { return }
        wasReady = isReady
        onChange?()
    }
}

/// Всё, что художник должен знать о ролике и экране.
struct EmbeddedScene {
    var videoID = "", time: TimeInterval = 0, duration: TimeInterval = 0
    var isPlaying = false, isVisible = true, isCalm = false
    var palette = FogPalette.dark
    var transcript = SpokenTranscript(cues: [])
    var corner = CGSize.zero
    var line: Int?, word: Int?
    /// Осциллографу есть что рисовать.
    var hasSound = false

    /// Время идёт всегда, поэтому само по себе новостью не считается.
    func differs(from other: Self?) -> Bool {
        guard let other else { return true }
        return videoID != other.videoID || isPlaying != other.isPlaying || isVisible != other.isVisible || isCalm != other.isCalm
            || palette != other.palette || corner != other.corner || line != other.line || word != other.word
            || hasSound != other.hasSound || transcript != other.transcript
    }

    var voice: SheetScope.Voice {
        SheetScope.Voice(videoID: videoID, time: time, duration: duration, isPlaying: isPlaying, isVisible: isVisible)
    }
}
#endif
