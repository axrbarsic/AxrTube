#if os(iOS)
import AVKit
import UIKit

/// Место видео на экране Flutter. Таких мест бывает несколько подряд: страница ролика, мини-плеер, Shorts.
public final class EmbeddedPicture: UIView {
    private let picture: PlayerPictureView
    private let floating = PictureInPicture()

    /// Последнее показанное место: из него видео уходит в окошко.
    private static weak var latest: EmbeddedPicture?
    private static var allowsFloating = false

    public init(player: EmbeddedPlayer) {
        picture = PlayerPictureView(player: player.player)
        super.init(frame: .zero)
        picture.frame = bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        picture.isUserInteractionEnabled = false
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        Self.latest = self
        floating.attach(to: picture.playerLayer) {}
        floating.startsAutomatically = Self.allowsFloating
    }

    /// Уходить ли в окошко, когда приложение сворачивают.
    public static func allowFloating(_ isAllowed: Bool) {
        allowsFloating = isAllowed
        latest?.floating.startsAutomatically = isAllowed
    }

    /// Кнопка в плеере. `false`, если окошко сейчас невозможно.
    public static func float() -> Bool {
        guard let floating = latest?.floating, floating.isAvailable else { return false }
        floating.toggle()
        return true
    }
}
#endif
