#if os(iOS)
import AVKit
import UIKit

/// Системная кнопка выбора телевизора для экранов на Flutter.
public final class EmbeddedRoutePicker: UIView, @MainActor AVRoutePickerViewDelegate {
    private let player: EmbeddedPlayer
    private let button = AVRoutePickerView()

    public init(player: EmbeddedPlayer, tint: UIColor) {
        self.player = player
        super.init(frame: .zero)
        button.prioritizesVideoDevices = true
        button.tintColor = tint
        button.activeTintColor = .systemBlue
        button.delegate = self
        button.frame = bounds
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        button.accessibilityLabel = "Трансляция"
        addSubview(button)
    }

    private static var spare: EmbeddedRoutePicker?

    /// Тот же системный список по значку, который рисует Flutter: своё окно iOS над лентой мешало бы прокрутке.
    /// `false` — система не дала кнопку, список открывается только из плеера.
    public static func present(for player: EmbeddedPlayer) -> Bool {
        let window = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let window else { return false }
        let picker = spare ?? EmbeddedRoutePicker(player: player, tint: .clear)
        spare = picker
        if picker.window !== window {
            picker.frame = CGRect(x: window.bounds.maxX - 44, y: window.safeAreaInsets.top, width: 44, height: 44)
            picker.isUserInteractionEnabled = false
            picker.accessibilityElementsHidden = true
            window.insertSubview(picker, at: 0)
            picker.layoutIfNeeded()
        }
        guard let press = picker.button.subviews.lazy.compactMap({ $0 as? UIButton }).first else { return false }
        press.sendActions(for: .touchUpInside)
        return true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public func routePickerViewWillBeginPresentingRoutes(_ button: AVRoutePickerView) { player.pickerOpened() }
    public func routePickerViewDidEndPresentingRoutes(_ button: AVRoutePickerView) { player.pickerClosed() }
}
#endif
