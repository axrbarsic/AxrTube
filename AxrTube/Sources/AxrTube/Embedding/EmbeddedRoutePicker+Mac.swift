#if os(macOS)
import AVKit

/// Системный список телевизоров AirPlay на Mac.
@MainActor
public final class EmbeddedRoutePicker: NSView, @MainActor AVRoutePickerViewDelegate {
    private let player: EmbeddedPlayer
    private let button = AVRoutePickerView()

    public init(player: EmbeddedPlayer, tint: NSColor) {
        self.player = player
        super.init(frame: .zero)
        button.player = player.player
        button.delegate = self
        button.isRoutePickerButtonBordered = false
        button.setRoutePickerButtonColor(tint, for: .normal)
        button.setRoutePickerButtonColor(.systemBlue, for: .active)
        button.frame = bounds
        button.autoresizingMask = [.width, .height]
        button.toolTip = "AirPlay"
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public func routePickerViewWillBeginPresentingRoutes(_: AVRoutePickerView) { player.pickerOpened() }
    public func routePickerViewDidEndPresentingRoutes(_: AVRoutePickerView) { player.pickerClosed() }
}
#endif
