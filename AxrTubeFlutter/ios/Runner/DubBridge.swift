import AxrTube
import CryptoKit
import Flutter
import UIKit
import VoiceStage

/// Команды русскому голосу и новости от него.
@MainActor
final class DubBridge {
    private let dubber: Dubber
    private let interpreter = Interpreter()
    private let sleep = SleepHold()

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        dubber = Dubber(DubbedVideo(player))
        let channel = FlutterMethodChannel(name: "axrtube/dub", binaryMessenger: registrar.messenger())
        dubber.news = { id, supply, ratio, talks, plan, problem in
            var facts: [String: Any] = ["id": id, "supply": supply * 1000, "ratio": ratio, "talks": talks, "plan": plan]
            facts["error"] = problem
            channel.invokeMethod("news", arguments: facts)
        }
        dubber.note = { id, text in channel.invokeMethod("note", arguments: ["id": id, "text": text]) }
        dubber.pieces = { id, piece in
            channel.invokeMethod("piece", arguments: [
                "id": id, "index": piece.index, "at": Int(piece.at * 1000), "end": Int(piece.end * 1000),
                "text": piece.text, "sound": FlutterStandardTypedData(bytes: piece.sound),
            ])
        }
        channel.setMethodCallHandler { [dubber, interpreter, sleep] call, result in
            switch call.method {
            case "start":
                let asked = Words(call.arguments)
                guard let id = asked.text("id"), let folder = asked.text("folder"), let phrases = Self.phrases(call.arguments) else { return result(false) }
                dubber.start(
                    id: id, folder: folder, speaker: Int(asked.number("speaker") ?? 0), phrases: phrases, isAway: asked.isOn("away")
                )
                result(true)
            case "place":
                let asked = Words(call.arguments)
                dubber.follow(id: asked.text("id") ?? "", place: (asked.number("at") ?? 0) / 1000, isPlaying: asked.isOn("playing"))
                result(nil)
            case "more":
                dubber.more(id: Words(call.arguments).text("id") ?? "", Self.phrases(call.arguments) ?? [])
                result(nil)
            case "cast":
                let asked = Words(call.arguments), map = call.arguments as? [String: Any]
                let places = map?["places"] as? [Int] ?? [], voices = map?["voices"] as? [Int] ?? []
                dubber.cast(id: asked.text("id") ?? "", Dictionary(zip(places, voices)) { $1 }, isWhole: asked.isOn("whole"))
                result(nil)
            case "hold":
                do {
                    try sleep.set(call.arguments as? Bool ?? false)
                    result(nil)
                } catch {
                    result(FlutterError(code: "hold", message: error.localizedDescription, details: nil))
                }
            case "stop":
                dubber.stop()
                result(nil)
            case "add":
                let asked = Words(call.arguments), places = (call.arguments as? [String: Any])?["places"] as? [Int] ?? []
                dubber.add(id: asked.text("id") ?? "", zip(places, asked.texts("texts")).map { ($0, $1) })
                result(nil)
            case "translate":
                let asked = Words(call.arguments)
                Task { @MainActor in
                    result(await interpreter.translate(
                        folder: asked.text("folder") ?? "", language: asked.text("language") ?? "", to: asked.text("target") ?? "ru",
                        texts: asked.texts("texts")
                    ))
                }
            case "rest":
                interpreter.rest()
                result(nil)
            case "hash", "blob":
                let path = call.arguments as? String ?? "", isBlob = call.method == "blob"
                Task { @MainActor in result(await Self.hash(path, isBlob: isBlob)) }
            default: result(FlutterMethodNotImplemented)
            }
        }
    }

    private static func phrases(_ arguments: Any?) -> [Phrase]? {
        let map = arguments as? [String: Any], times = map?["times"] as? [NSNumber] ?? []
        // Пустое место — перевод придёт позже.
        let texts = (map?["texts"] as? [Any] ?? []).map { $0 as? String }
        guard times.count == texts.count * 2 else { return nil }
        return texts.enumerated().map { index, text in
            Phrase(at: times[index * 2].doubleValue / 1000, end: times[index * 2 + 1].doubleValue / 1000, text: text)
        }
    }

    /// Сумма SHA-256 или та, под которой файл хранит git: там перед файлом стоит его размер.
    @concurrent private nonisolated static func hash(_ path: String, isBlob: Bool) async -> String? {
        guard let data = try? Data(contentsOf: URL(filePath: path), options: .alwaysMapped) else { return nil }
        func text(_ sum: some Sequence<UInt8>) -> String { sum.map { String(format: "%02x", $0) }.joined() }
        guard isBlob else { return text(SHA256.hash(data: data)) }
        var sum = Insecure.SHA1()
        sum.update(data: Data("blob \(data.count)\0".utf8))
        sum.update(data: data)
        return text(sum.finalize())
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
