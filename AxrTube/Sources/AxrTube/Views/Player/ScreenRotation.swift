#if os(iOS)
import AxrTubeCore
import UIKit

/// Поворачивает экран вместе с плеером: всё приложение вертикальное,
/// горизонтальной бывает только страница ролика.
@MainActor
final class ScreenRotation {
    enum Side { case portrait, landscape }

    static let shared = ScreenRotation()
    private var rotation: Task<Void, Never>?

    var isLandscape = false {
        didSet { if isLandscape != oldValue { turn() } }
    }

    private var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
    }

    /// Как держат телефон. Лежащий на столе телефон этого не знает, тогда важно, что на экране.
    var deviceSide: Side {
        let device = UIDevice.current.orientation
        let landscape = device.isValidInterfaceOrientation
            ? device.isLandscape : scene?.effectiveGeometry.interfaceOrientation.isLandscape ?? false
        return landscape ? .landscape : .portrait
    }

    private func turn() {
        guard let scene else { return }
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        let wanted: UIInterfaceOrientationMask = isLandscape ? .landscape : .portrait
        rotation?.cancel()
        rotation = Task {
            // UIKit сначала должен узнать, что поворот теперь разрешён.
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: wanted), errorHandler: noteRefusedRotation)
        }
    }
}

/// UIKit вызывает обработчик не в главном потоке, поэтому он не принадлежит главному актёру.
@Sendable private func noteRefusedRotation(_ error: any Error) {
    AppLog(category: "Screen").error("[rotation] \(error.localizedDescription)")
}
#endif
