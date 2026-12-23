import UIKit

/// Разрешает все положения экрана, кроме перевёрнутого. Когда поворачиваться
/// на самом деле, решает страница ролика; остальное приложение вертикальное.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .allButUpsideDown
    }
}
