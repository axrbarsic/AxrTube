import AxrTube
import UIKit

/// Разрешает все положения экрана, кроме перевёрнутого. Когда поворачиваться
/// на самом деле, решает страница ролика; остальное приложение вертикальное.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NewsWakeups.register()
        DownloadMarathon.shared.register()
        return true
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .allButUpsideDown
    }
}
