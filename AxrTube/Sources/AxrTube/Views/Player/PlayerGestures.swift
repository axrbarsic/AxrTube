#if os(iOS)
import AxrTubeCore
import SwiftUI

enum PlayerGesture: Equatable {
    case tap
    /// Два касания у края и каждое следующее; `total` — сколько секунд набралось подряд.
    case seek(forward: Bool, total: Int)
    case holdBegan, holdEnded
    /// Палец ведут вниз или вверх; расстояние в точках.
    case dragged(CGFloat)
    case dragCancelled
    case swipeDown, swipeUp
}

/// Жесты поверх видео. Сделаны на UIKit: SwiftUI не умеет ждать второго касания, не задерживая перетаскивание.
struct PlayerGestures: UIViewRepresentable {
    let isEnabled: Bool
    let action: (PlayerGesture) -> Void

    func makeUIView(context: Context) -> PlayerGestureView { PlayerGestureView() }

    func updateUIView(_ view: PlayerGestureView, context: Context) {
        view.action = action
        for recognizer in view.gestureRecognizers ?? [] where recognizer.isEnabled != isEnabled {
            recognizer.isEnabled = isEnabled
        }
    }
}

final class PlayerGestureView: UIView, UIGestureRecognizerDelegate {
    var action: (PlayerGesture) -> Void = { _ in }
    private var tapSeek = TapSeek()
    /// Работает только сразу после перемотки, вместо обычных касаний.
    private lazy var further = UITapGestureRecognizer(target: self, action: #selector(seekTapped))

    init() {
        super.init(frame: .zero)
        let double = UITapGestureRecognizer(target: self, action: #selector(seekTapped))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        single.require(toFail: double)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.4
        for tap in [double, single, further] { tap.delegate = self }
        for recognizer in [double, single, further, hold, UIPanGestureRecognizer(target: self, action: #selector(dragged))] {
            addGestureRecognizer(recognizer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Короткое движение — случайность; движение вбок плеер не понимает, как и YouTube.
    static func swipe(_ distance: CGPoint) -> PlayerGesture {
        guard abs(distance.y) > max(40, abs(distance.x)) else { return .dragCancelled }
        return distance.y > 0 ? .swipeDown : .swipeUp
    }

    @objc private func tapped() { action(.tap) }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        (recognizer === further) == tapSeek.isRunning(at: touch.timestamp)
    }

    @objc private func seekTapped(_ recognizer: UITapGestureRecognizer) {
        let forward = recognizer.location(in: self).x >= bounds.midX
        action(.seek(forward: forward, total: tapSeek.add(forward: forward, at: ProcessInfo.processInfo.systemUptime)))
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: action(.holdBegan)
        case .ended, .cancelled, .failed: action(.holdEnded)
        default: break
        }
    }

    @objc private func dragged(_ recognizer: UIPanGestureRecognizer) {
        let distance = recognizer.translation(in: self)
        switch recognizer.state {
        case .changed: if abs(distance.y) > abs(distance.x) { action(.dragged(distance.y)) }
        case .ended: action(Self.swipe(distance))
        case .cancelled, .failed: action(.dragCancelled)
        default: break
        }
    }
}
#endif
