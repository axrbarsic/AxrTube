#if os(iOS)
import SwiftUI

/// Сообщает, что пальца коснулись, и сразу уступает. `DragGesture` с нулевым
/// сдвигом для этого не годится: он держит палец, и список под ним не прокручивается.
struct TouchDownObserver: UIGestureRecognizerRepresentable {
    let onTouch: () -> Void

    func makeUIGestureRecognizer(context: Context) -> Recognizer { Recognizer() }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) { recognizer.onTouch = onTouch }

    final class Recognizer: UIGestureRecognizer {
        var onTouch: () -> Void = {}

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            onTouch()
            state = .failed
        }
    }
}
#endif
