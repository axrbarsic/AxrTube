import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    /// Приложение открыли ссылкой magnet или файлом.
    override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        super.scene(scene, willConnectTo: session, options: options)
        options.urlContexts.forEach { Gifts.shared.take($0.url) }
    }

    override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        contexts.forEach { Gifts.shared.take($0.url) }
    }
}
