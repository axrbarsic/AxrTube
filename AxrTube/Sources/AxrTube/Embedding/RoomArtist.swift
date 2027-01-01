#if os(iOS)
import MetalKit

/// Комната через камеру для `EmbeddedEffect`. Камера и нейросеть работают, только пока комната на экране.
final class RoomArtist: EmbeddedArtist {
    var onJump: ((TimeInterval) -> Void)?
    var onState: ((RoomSight.State) -> Void)?
    private let driver = WaveformFrameDriver()
    private let camera = RoomCamera()
    private let sight = RoomSight()
    private let painter: RoomPainter
    private var model: URL?
    private var isFront = false, isVisible = false, isAsked = false
    /// `nil` — ещё не спрашивали.
    private var isAllowed: Bool?

    init() { painter = RoomPainter(driver: driver, camera: camera) }

    func start(_ view: MTKView, failed: @escaping () -> Void) { painter.start(view, failed: failed) }

    func look(model: URL?, isFront: Bool) {
        if isFront != self.isFront || model == nil { painter.forget() }
        if model != self.model { sight.stop() }
        (self.model, self.isFront, isAsked) = (model, isFront, true)
        settle()
    }

    func follow(_ scene: inout EmbeddedScene) { scene.hasSound = driver.hasEnvelope }

    func show(_ scene: EmbeddedScene, on view: MTKView) {
        driver.synchronize(videoID: scene.videoID, time: scene.time, duration: scene.duration,
                           running: scene.isPlaying && scene.isVisible, reduceMotion: scene.isCalm)
        painter.show(view, isPlaying: scene.isPlaying && scene.hasSound, isVisible: scene.isVisible, calm: scene.isCalm)
        if scene.isVisible != isVisible {
            isVisible = scene.isVisible
            settle()
        }
    }

    private func settle() {
        guard isVisible, isAsked else { return rest() }
        switch isAllowed {
        case nil:
            Task { [weak self] in
                let isAllowed = await RoomCamera.isAllowed()
                guard let self, self.isAllowed == nil else { return }
                self.isAllowed = isAllowed
                settle()
            }
        case false?: onState?(.denied)
        case true?:
            camera.run(isFront: isFront) { [weak self] in self?.onState?(.blind) }
            guard let model else { onState?(.flat); return }
            sight.start(model: model, { [camera] in camera.frame }, tell: { [weak self] in self?.onState?($0) },
                        found: { [weak self] in self?.painter.feel($0) })
        }
    }

    private func rest() {
        camera.stop()
        sight.stop()
    }

    func stop() {
        isVisible = false
        rest()
        driver.stop()
        painter.stop()
    }
}
#endif
