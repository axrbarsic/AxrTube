#if os(iOS) || os(macOS)
import AxrTubeCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Место видео на экране Flutter. Таких мест бывает несколько подряд: страница ролика, мини-плеер, Shorts.
/// Само видео одно на всех, его держит `EmbeddedScreen`.
public final class EmbeddedPicture: SystemView {
    private let screen: EmbeddedScreen

    public init(player: EmbeddedPlayer) {
        screen = player.screen
        super.init(frame: .zero)
        backgroundColor = .black
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    #if os(iOS)
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        screen.update(self, isNew: window != nil)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        screen.update(self)
    }
    #else
    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        screen.update(self, isNew: window != nil)
    }

    override public func layout() {
        super.layout()
        screen.update(self)
    }
    #endif
}

extension EmbeddedPlayer {
    /// Уходить ли в окошко, когда приложение сворачивают.
    public func allowFloating(_ isAllowed: Bool) { screen.allowsFloating = isAllowed }

    /// Кнопка в плеере. `false`, если окошко сейчас невозможно.
    public func float() -> Bool { screen.float() }
}
#endif
