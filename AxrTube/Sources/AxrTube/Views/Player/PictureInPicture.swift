#if os(iOS) || os(macOS)
import AVKit
import Observation

/// «Картинка в картинке» для слоя плеера. Система включает её сама, когда приложение сворачивают.
@MainActor
@Observable
final class PictureInPicture: NSObject {
    private(set) var isActive = false
    private(set) var isPossible = false
    var isAvailable: Bool { isActive || isPossible }
    /// Включать ли окошко самому, когда приложение сворачивают.
    @ObservationIgnored var startsAutomatically = true {
        didSet {
            #if os(iOS)
            controller?.canStartPictureInPictureAutomaticallyFromInline = startsAutomatically
            #endif
        }
    }

    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private var onStart: (() -> Void)?

    /// Один управляющий на всю жизнь слоя: новый ролик его не меняет.
    func attach(to layer: AVPlayerLayer, onStart: @escaping () -> Void) {
        guard controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = AVPictureInPictureController(playerLayer: layer) else { return }
        self.onStart = onStart
        self.controller = controller
        #if os(iOS)
        controller.canStartPictureInPictureAutomaticallyFromInline = startsAutomatically
        #endif
        controller.delegate = self
        observation = controller.observe(\.isPictureInPicturePossible, options: .initial) { [weak self] controller, _ in
            let (sender, possible) = (ObjectIdentifier(controller), controller.isPictureInPicturePossible)
            Task { @MainActor in
                guard let self, self.controller.map(ObjectIdentifier.init) == sender else { return }
                self.isPossible = possible
            }
        }
    }

    func toggle() {
        if isActive { stop() } else if isPossible { controller?.startPictureInPicture() }
    }

    func stop() {
        if isActive { controller?.stopPictureInPicture() }
    }

    func release() {
        (controller, observation, onStart) = (nil, nil, nil)
        (isActive, isPossible) = (false, false)
    }
}

extension PictureInPicture: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = true
        onStart?()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = false
    }

    /// Страница уже на месте, поэтому видео возвращается в неё без паузы.
    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void
    ) {
        completion(true)
    }
}
#endif
