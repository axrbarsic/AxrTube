import Flutter
import UIKit
import VoiceStage

/// Команды переводчику: слушать, говорить, сохранять сказанное.
@MainActor
final class TalkBridge {
    private let talk: Talk
    private let reciter = Reciter()
    /// Растёт с каждой командой слушать или перестать: пока iPhone спрашивал о микрофоне, экран могли закрыть.
    private var wish = 0

    init(_ registrar: any FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "axrtube/talk", binaryMessenger: registrar.messenger())
        talk = Talk { news in
            DispatchQueue.main.async { channel.invokeMethod("news", arguments: Self.facts(news)) }
        }
        channel.setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated {
                guard let self else { return result(nil) }
                let asked = Words(call.arguments)
                switch call.method {
                case "start":
                    let order = TalkOrder(
                        folder: asked.text("folder") ?? "", languages: asked.text("languages") ?? "", people: asked.text("people") ?? "",
                        patience: Int(asked.number("patience") ?? 1300), isQuiet: asked.isOn("quiet"), withoutNoise: asked.isOn("clean")
                    )
                    self.start(order) { channel.invokeMethod("news", arguments: ["state": $0]) }
                case "mute": self.talk.mute(call.arguments as? Bool ?? false)
                case "stop": self.stop()
                case "say":
                    Task { @MainActor in
                        result(await self.reciter.say(
                            asked.text("text") ?? "", language: asked.text("language") ?? "ru", folder: asked.text("folder") ?? "",
                            speaker: Int(asked.number("speaker") ?? 0)
                        ))
                    }
                    return
                case "play":
                    let path = call.arguments as? String ?? ""
                    Task { @MainActor in result(await self.reciter.play(path)) }
                    return
                case "keep":
                    return result(self.talk.keep(
                        from: Int(asked.number("from") ?? 0), to: Int(asked.number("to") ?? 0), URL(filePath: asked.text("path") ?? "")
                    ))
                case "hush": self.reciter.hush()
                case "rest": self.reciter.rest()
                default: return result(FlutterMethodNotImplemented)
                }
                result(nil)
            }
        }
    }

    private func start(_ order: TalkOrder, _ tell: @escaping @MainActor (String) -> Void) {
        wish += 1
        let mine = wish
        Task { @MainActor in
            let isAllowed = await Talk.mayListen()
            guard mine == wish else { return tell("over") }
            if isAllowed { talk.start(order) } else { tell("denied") }
        }
    }

    private func stop() {
        wish += 1
        talk.stop()
    }

    private nonisolated static func facts(_ news: TalkNews) -> [String: Any] {
        switch news {
        case .listening(let people): ["state": "listening", "people": people]
        case .lines(let lines): ["lines": lines]
        case .level(let level, let lost): ["level": level, "lost": lost]
        case .over(nil): ["state": "over"]
        case .over(let why?): ["state": "failed", "why": why]
        }
    }
}

/// Команды тому, кто различает людей в ролике.
@MainActor
final class CrowdBridge {
    private let crowd = Crowd()

    init(_ registrar: any FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "axrtube/crowd", binaryMessenger: registrar.messenger())
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [crowd] _ in crowd.isAway = true }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [crowd] _ in crowd.isAway = false }
        channel.setMethodCallHandler { [crowd] call, result in
            switch call.method {
            case "isHere": result(true)
            case "hear":
                let asked = Words(call.arguments), id = asked.text("id") ?? ""
                Task { @MainActor in
                    result(await crowd.hear(URL(filePath: asked.text("path") ?? ""), model: asked.text("model") ?? "") { lines, place in
                        DispatchQueue.main.async { channel.invokeMethod("news", arguments: ["id": id, "lines": lines, "place": place]) }
                    })
                }
            case "stop":
                crowd.stop()
                result(nil)
            default: result(FlutterMethodNotImplemented)
            }
        }
    }
}
