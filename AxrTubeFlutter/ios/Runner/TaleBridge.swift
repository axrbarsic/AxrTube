import AVKit
import Flutter
import NaturalLanguage
import Photos
import UIKit
import VoiceStage

/// «Текст в видео»: язык текста, озвучка в файл и сборка квадратного видео.
@MainActor
final class TaleBridge {
    private final class Switch: @unchecked Sendable {
        private let lock = NSLock()
        private var value = true
        var isOn: Bool { lock.withLock { value } }
        func turnOff() { lock.withLock { value = false } }
    }

    private let voice = TaleVoice()
    private let channel: FlutterMethodChannel
    private var going = Switch()
    private var farewells = 0

    init(_ registrar: any FlutterPluginRegistrar) {
        channel = FlutterMethodChannel(name: "axrtube/tale", binaryMessenger: registrar.messenger())
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.farewells += 1 }
        }
        channel.setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated {
                guard let self else { return result(nil) }
                Task { @MainActor in
                    do { result(try await self.obey(call)) } catch {
                        result(FlutterError(code: "tale", message: error.localizedDescription, details: nil))
                    }
                }
            }
        }
    }

    private func obey(_ call: FlutterMethodCall) async throws -> Any? {
        let asked = Words(call.arguments), path = call.arguments as? String ?? ""
        switch call.method {
        case "language":
            return NLLanguageRecognizer.dominantLanguage(for: path)?.rawValue
        case "open":
            return await voice.open(folder: asked.text("folder") ?? "", speaker: Int(asked.number("speaker") ?? 0), sound: URL(filePath: asked.text("sound") ?? ""), from: Int(asked.number("from") ?? 0))
        case "say":
            let said = await voice.say(
                asked.text("text") ?? "", language: asked.text("language") ?? "ru", speed: asked.number("speed") ?? 1,
                steps: Int(asked.number("steps") ?? 8), pause: Int(asked.number("pause") ?? 0),
                speaker: asked.number("speaker").map { Int($0) }
            )
            return said.map { ["at": $0.at, "length": $0.length, "gaps": $0.gaps, "end": $0.end] }
        case "close":
            await voice.close()
        case "stop":
            going.turnOff()
        case "film":
            return try await film(call.arguments as? [String: Any] ?? [:])
        case "join":
            return try await join(call.arguments as? [String: Any] ?? [:])
        case "watch":
            watch(URL(filePath: path))
        case "keep":
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: URL(filePath: path))
            }
        default: return FlutterMethodNotImplemented
        }
        return nil
    }

    private func film(_ about: [String: Any]) async throws -> Bool {
        let texts = about["texts"] as? [String] ?? [], times = about["times"] as? [Int] ?? []
        let joined = Set(about["joined"] as? [Int] ?? []), starts = Set(about["starts"] as? [Int] ?? [])
        let words = zip(texts, times).enumerated().map { index, word in
            FilmWord(text: word.0, at: Double(word.1) / 1000, isJoined: joined.contains(index), startsParagraph: starts.contains(index))
        }
        let sound = URL(filePath: about["sound"] as? String ?? ""), out = URL(filePath: about["out"] as? String ?? "")
        let rate = about["rate"] as? Int ?? 44100, from = about["from"] as? Int ?? 0, to = about["to"] as? Int ?? 0
        return try await insist { isOn, onPart in
            // Рисовать для свёрнутого приложения бесполезно: видеочип не примет.
            while await UIApplication.shared.applicationState == .background, isOn() { try await Task.sleep(for: .milliseconds(300)) }
            return try await TaleFilm.draw(sound: sound, rate: rate, words: words, from: from, to: to, out: out, isOn: isOn, onPart: onPart)
        }
    }

    private func join(_ about: [String: Any]) async throws -> Bool {
        let parts = (about["parts"] as? [String] ?? []).map { URL(filePath: $0) }, piece = about["piece"] as? Int ?? 0
        let sound = URL(filePath: about["sound"] as? String ?? ""), out = URL(filePath: about["out"] as? String ?? "")
        let rate = about["rate"] as? Int ?? 44100
        return try await insist { isOn, onPart in
            try await TaleFilm.join(parts, piece: piece, sound: sound, rate: rate, to: out, isOn: isOn, onPart: onPart)
        }
    }

    private typealias Job = @Sendable (_ isOn: @escaping @Sendable () -> Bool, _ onPart: @escaping @Sendable (Double) -> Void) async throws -> Bool

    /// Свёрнутому приложению iPhone видеочип не даёт. Вернулись — делаем этот кусок заново, прошлые целы.
    private func insist(_ job: Job) async throws -> Bool {
        let isGoing = Switch()
        going = isGoing
        while true {
            let left = farewells
            do {
                return try await job({ isGoing.isOn }) { part in
                    DispatchQueue.main.async { [weak self] in self?.channel.invokeMethod("part", arguments: part) }
                }
            } catch {
                guard farewells != left || UIApplication.shared.applicationState != .active, isGoing.isOn else { throw error }
                while UIApplication.shared.applicationState != .active, isGoing.isOn { try await Task.sleep(for: .milliseconds(300)) }
            }
        }
    }

    private func watch(_ file: URL) {
        let screen = AVPlayerViewController()
        screen.player = AVPlayer(url: file)
        SystemSheets.top?.present(screen, animated: true) { screen.player?.play() }
    }
}
