import AxrTube
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var bridges: [AnyObject] = []

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AxrTube") else { return }
        let player = EmbeddedPlayer()
        bridges = [
            PlayerBridge(registrar, player), EffectBridge(registrar, player), ScopeBridge(registrar, player),
            StreamBridge(registrar.messenger()), DeviceBridge(registrar, player), VoiceBridge(registrar),
            TranslationBridge(registrar), BeaconBridge(registrar), AirBridge(registrar), FilmFiles(registrar),
            IphoneBridge(registrar.messenger()), WebBridge(registrar), ParcelDesk(registrar),
            DubBridge(registrar, player), EarBridge(registrar), TaleBridge(registrar),
            TalkBridge(registrar), CrowdBridge(registrar),
        ]
    }
}
