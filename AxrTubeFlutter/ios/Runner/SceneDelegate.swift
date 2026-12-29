import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    /// Приложение открыли ссылкой magnet или файлом.
    override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        super.scene(scene, willConnectTo: session, options: options)
        Gifts.shared.take(options.urlContexts.map(\.url))
    }

    override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        Gifts.shared.take(contexts.map(\.url))
    }
}
