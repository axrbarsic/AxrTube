import Flutter
import UIKit
import VoiceStage

/// Команды распознаванию речи и услышанные слова.
@MainActor
final class EarBridge {
    private let ear = Ear()

    init(_ registrar: any FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "axrtube/ears", binaryMessenger: registrar.messenger())
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [ear] _ in ear.isAway = true }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [ear] _ in ear.isAway = false }
        channel.setMethodCallHandler { [ear] call, result in
            let asked = Words(call.arguments), file = URL(filePath: asked.text("path") ?? ""), folder = asked.text("folder") ?? ""
            switch call.method {
            case "language":
                Task { @MainActor in result(await ear.language(of: file, folder: folder)) }
            case "hear":
                let id = asked.text("id") ?? ""
                Task { @MainActor in
                    let isWhole = await ear.hear(
                        file, folder: folder, model: asked.text("model") ?? "", language: asked.text("language") ?? ""
                    ) { words, place in
                        DispatchQueue.main.async {
                            channel.invokeMethod("heard", arguments: ["id": id, "words": words, "place": place * 1000])
                        }
                    }
                    result(isWhole)
                }
            case "stop":
                ear.stop()
                result(nil)
            default: result(FlutterMethodNotImplemented)
            }
        }
    }
}
