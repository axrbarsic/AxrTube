import AxrTube
import Flutter

/// Команды экрана эффектам: создать, показать, рассказать новости, убрать.
@MainActor
final class EffectBridge {
    private let player: EmbeddedPlayer
    private let channel: FlutterMethodChannel
    private var effects: [Int: EmbeddedEffect] = [:]
    private var last = 0

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        self.player = player
        channel = FlutterMethodChannel(name: "axrtube/effects", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated { result(self?.obey(call)) }
        }
        registrar.register(EffectFactory { [weak self] in self?.effects[$0]?.view }, withId: "axrtube/effect")
        EmbeddedMeter.listen { [weak self] name, rate, granted, scale in
            guard let self else { return }
            for (id, effect) in effects where effect.meterName == name {
                channel.invokeMethod("measured", arguments: ["id": id, "rate": rate, "granted": granted, "scale": scale])
            }
        }
    }

    private func obey(_ call: FlutterMethodCall) -> Any? {
        let words = Words(call.arguments)
        if call.method == "create" { return create(words.text("kind") ?? "") }
        guard let id = words.number("id").map({ Int($0) }), let effect = effects[id] else { return nil }
        switch call.method {
        case "show":
            effect.show(isPlaying: words.isOn("isPlaying"), isVisible: words.isOn("isVisible"), isCalm: words.isOn("isCalm"),
                        theme: words.text("theme") ?? "dark")
        case "tell": tell(effect, words.map("news"))
        case "dispose":
            effect.stop()
            effects[id] = nil
        // Размер задаёт само окно, касания оно ловит тоже само.
        default: break
        }
        return nil
    }

    private func create(_ kind: String) -> Any {
        guard let effect = EmbeddedEffect(kind: kind, player: player) else {
            return FlutterError(code: "kind", message: "Нет такого эффекта", details: nil)
        }
        last += 1
        let id = last
        effects[id] = effect
        effect.onFailed = { [channel] in channel.invokeMethod("failed", arguments: ["id": id]) }
        effect.onRoom = { [channel] in channel.invokeMethod("room", arguments: ["id": id, "state": $0]) }
        effect.onJump = { [channel] in channel.invokeMethod("jump", arguments: ["id": id, "seconds": $0]) }
        return id
    }

    private func tell(_ effect: EmbeddedEffect, _ news: Words) {
        // Касания приходят и отсюда, но окно их уже поймало.
        if news.has("touch") || news.has("release") { return }
        if let corner = news.numbers("corner"), corner.count == 2 { effect.setCorner(CGSize(width: corner[0], height: corner[1])) }
        if news.has("isFront") { effect.setRoom(model: news.text("model"), isFront: news.isOn("isFront")) }
        if let phrases = news.list("phrases") {
            effect.setPhrases(phrases.map { ($0.texts("words"), $0.numbers("starts") ?? []) })
        }
        effect.wake()
    }
}

private final class EffectFactory: NSObject, FlutterPlatformViewFactory {
    private let find: @MainActor (Int) -> UIView?

    init(_ find: @escaping @MainActor (Int) -> UIView?) { self.find = find }

    func createArgsCodec() -> any FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

    func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> any FlutterPlatformView {
        MainActor.assumeIsolated { HostedView((arguments as? Int).flatMap(find) ?? UIView()) }
    }
}
