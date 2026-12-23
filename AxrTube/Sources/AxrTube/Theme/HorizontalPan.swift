#if os(iOS)
import SwiftUI
import UIKit

/// Горизонтальное движение пальца внутри вертикального списка. Начинается, только
/// если палец явно пошёл вбок, поэтому прокрутка остаётся за списком.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChange: (CGFloat) -> Void
    /// `nil` — жест отменён.
    let onEnd: (CGFloat?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Arbiter { Arbiter() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let shift = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: onChange(shift)
        case .ended: onEnd(shift)
        case .cancelled, .failed: onEnd(nil)
        default: break
        }
    }

    final class Arbiter: NSObject, UIGestureRecognizerDelegate {
        /// Край экрана принадлежит системному возврату назад.
        private static let edge: CGFloat = 24

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            touch.location(in: nil).x > Self.edge
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.5
        }

        /// Возврат назад свайпом по содержимому ждёт, не наш ли это жест. Прокрутка не ждёт.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer) && !(other.view is UIScrollView)
        }
    }
}
#endif
