#if os(iOS)
import UIKit

/// Место видео на экране Flutter. Таких мест бывает несколько подряд: страница ролика, мини-плеер, Shorts.
/// Само видео одно на всех, его держит `EmbeddedScreen`.
public final class EmbeddedPicture: UIView {
    private let screen: EmbeddedScreen

    public init(player: EmbeddedPlayer) {
        screen = player.screen
        super.init(frame: .zero)
        backgroundColor = .black
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        screen.update(self, isNew: window != nil)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        screen.update(self)
    }
}

extension EmbeddedPlayer {
    /// Уходить ли в окошко, когда приложение сворачивают.
    public func allowFloating(_ isAllowed: Bool) { screen.allowsFloating = isAllowed }

    /// Кнопка в плеере. `false`, если окошко сейчас невозможно.
    public func float() -> Bool { screen.float() }
}
#endif
