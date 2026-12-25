import AxrTube
import Flutter

/// Живой звук для «Луча». Пока его не смотрят, ничего не считает.
@MainActor
final class ScopeBridge {
    private let news: NewsStream
    private var scope: EmbeddedScope?

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        news = NewsStream("axrtube/scope", registrar)
        news.onListen = { [weak self, player] in
            guard let self else { return }
            scope?.stop()
            scope = EmbeddedScope(player: player) { [news] in news.say(FlutterStandardTypedData(doubles: $0)) }
        }
        news.onCancel = { [weak self] in
            self?.scope?.stop()
            self?.scope = nil
        }
    }
}

/// Голосовой поиск: слушает, пока экран подписан.
@MainActor
final class VoiceBridge {
    private let news: NewsStream
    private var voice: EmbeddedVoice?

    init(_ registrar: any FlutterPluginRegistrar) {
        news = NewsStream("axrtube/voice", registrar)
        news.onListen = { [weak self] in
            guard let self else { return }
            voice?.stop()
            voice = EmbeddedVoice { [news] text, state in
                news.say(["text": text, "state": state].compactMapValues { $0 })
            }
        }
        news.onCancel = { [weak self] in
            self?.voice?.stop()
            self?.voice = nil
        }
    }
}

/// Кэш просмотра для экранов: сколько занято, предел, очистка и следующий ролик заранее.
@MainActor
final class StreamBridge {
    init(_ registrar: any FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "axrtube/streams", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { call, result in
            Task { @MainActor in result(await Self.answer(call)) }
        }
    }

    private static func answer(_ call: FlutterMethodCall) async -> Any? {
        switch call.method {
        case "size": return await EmbeddedStreams.size()
        case "has": return await EmbeddedStreams.has(call.arguments as? String ?? "")
        case "isWhole": 
            let asked = call.arguments as? [String: Any] ?? [:]
            return await EmbeddedStreams.isWhole(asked["id"] as? String ?? "", sound: asked["sound"] as? Bool == true)
        case "limit": await EmbeddedStreams.setLimit(megabytes: (call.arguments as? NSNumber)?.intValue ?? 4096)
        case "clear": await EmbeddedStreams.clear()
        case "prepare":
            let words = Words(call.arguments)
            guard var source = EmbeddedSource(words) else { return nil }
            source.keeps = true
            // Ответ сразу: минута ролика качается долго, а экрану ждать её незачем.
            Task { [source] in await EmbeddedStreams.prepare(source, maxHeight: nil) }
        default: return FlutterMethodNotImplemented
        }
        return nil
    }
}

/// Перевод стенограммы средствами iOS.
@MainActor
final class TranslationBridge {
    private let translator = EmbeddedTranslator()

    init(_ registrar: any FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "axrtube/translate", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { [translator] call, result in
            let texts = call.arguments as? [String] ?? []
            Task { @MainActor in result(await translator.translate(texts)) }
        }
    }
}
