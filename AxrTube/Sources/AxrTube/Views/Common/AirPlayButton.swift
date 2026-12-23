#if os(iOS)
import AVKit
import SwiftUI

/// Системная кнопка выбора приёмника AirPlay.
struct AirPlayButton: UIViewRepresentable {
    var tint = UIColor.white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let button = AVRoutePickerView()
        button.prioritizesVideoDevices = true
        button.activeTintColor = .systemBlue
        button.delegate = context.coordinator
        button.accessibilityIdentifier = "player.airPlay"
        return button
    }

    func updateUIView(_ button: AVRoutePickerView, context: Context) { button.tintColor = tint }

    func makeCoordinator() -> Journal { Journal() }

    /// Закрытый список ещё не значит, что приёмник выбран: это покажет только сам маршрут звука.
    final class Journal: NSObject, AVRoutePickerViewDelegate {
        nonisolated func routePickerViewWillBeginPresentingRoutes(_ button: AVRoutePickerView) {
            AudioDiagnostics.shared.record(event: "airplay.picker.open")
        }

        nonisolated func routePickerViewDidEndPresentingRoutes(_ button: AVRoutePickerView) {
            AudioDiagnostics.shared.record(event: "airplay.picker.closed")
        }
    }
}
#endif
