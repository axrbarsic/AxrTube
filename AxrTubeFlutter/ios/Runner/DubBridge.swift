import AxrTube
import CryptoKit
import Flutter
import UIKit
import VoiceStage

/// Команды русскому голосу и новости от него.
@MainActor
final class DubBridge {
    private let dubber: Dubber

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        dubber = Dubber(DubbedVideo(player))
        let channel = FlutterMethodChannel(name: "axrtube/dub", binaryMessenger: registrar.messenger())
        dubber.news = { id, supply, ratio, problem in
            channel.invokeMethod("news", arguments: ["id": id, "supply": supply * 1000, "ratio": ratio, "error": problem].compactMapValues { $0 })
        }
        channel.setMethodCallHandler { [dubber] call, result in
            switch call.method {
            case "start":
                let asked = Words(call.arguments), texts = asked.texts("texts")
                let times = (call.arguments as? [String: Any])?["times"] as? [NSNumber] ?? []
                guard let id = asked.text("id"), let folder = asked.text("folder"), times.count == texts.count * 2 else { return result(false) }
                dubber.start(id: id, folder: folder, speaker: Int(asked.number("speaker") ?? 0), phrases: texts.enumerated().map { index, text in
                    Phrase(at: times[index * 2].doubleValue / 1000, end: times[index * 2 + 1].doubleValue / 1000, text: text)
                })
                result(true)
            case "stop":
                dubber.stop()
                result(nil)
            case "hash":
                let path = call.arguments as? String ?? ""
                Task { @MainActor in result(await Self.hash(path)) }
            default: result(FlutterMethodNotImplemented)
            }
        }
    }

    @concurrent private nonisolated static func hash(_ path: String) async -> String? {
        guard let data = try? Data(contentsOf: URL(filePath: path), options: .alwaysMapped) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Плеер YouTube глазами голоса.
@MainActor
private final class DubbedVideo: DubbedPlayer {
    private let player: EmbeddedPlayer

    init(_ player: EmbeddedPlayer) { self.player = player }

    var place: Double { player.time }
    var pace: Float { player.pace }
    var isSounding: Bool { player.isSounding }
    var id: String? { player.videoID }
    var isAway: Bool { UIApplication.shared.applicationState == .background }
    var softness: Float {
        get { player.softness }
        set { player.softness = newValue }
    }
}
