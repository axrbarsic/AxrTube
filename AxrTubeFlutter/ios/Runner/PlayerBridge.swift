import AxrTube
import Flutter

/// Команды экрана плееру и обратно: что играет и на каком месте.
@MainActor
final class PlayerBridge {
    private let player: EmbeddedPlayer
    private let states: NewsStream

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        self.player = player
        states = NewsStream("axrtube/player/state", registrar)
        let commands = FlutterMethodChannel(name: "axrtube/player", binaryMessenger: registrar.messenger())
        player.onTurn = { commands.invokeMethod("turn", arguments: $0 ? "next" : "previous") }
        player.onReport = { [states] news in
            var news = news
            news["kept"] = (news["kept"] as? [Double]).map(FlutterStandardTypedData.init(doubles:))
            states.say(news)
        }
        states.onListen = { [player] in player.repeatReport() }
        commands.setMethodCallHandler { [player] call, result in
            MainActor.assumeIsolated { Self.obey(call, player, result) }
        }
        registrar.register(PictureFactory(player), withId: "axrtube/video")
        registrar.register(ReceiverFactory(player), withId: "axrtube/receivers")
    }

    private static func obey(_ call: FlutterMethodCall, _ player: EmbeddedPlayer, _ result: FlutterResult) {
        let value = call.arguments as? NSNumber
        switch call.method {
        case "open":
            guard let source = EmbeddedSource(Words(call.arguments)) else {
                return result(FlutterError(code: "no_url", message: "Нет адреса ролика", details: nil))
            }
            player.open(source)
        case "toggle": player.toggle()
        case "stop": player.stop()
        case "seek": player.seek(to: (value?.doubleValue ?? 0) / 1000)
        case "speed": player.setSpeed(value?.doubleValue ?? 1)
        case "quality": player.setQuality(value?.intValue)
        case "receiver": player.retryReceiver()
        case "receivers": return result(EmbeddedRoutePicker.present(for: player))
        case "sound": player.setSound(call.arguments as? String)
        default: return result(FlutterMethodNotImplemented)
        }
        result(nil)
    }
}

extension EmbeddedSource {
    init?(_ words: Words) {
        guard let id = words.text("id"), let url = words.text("url").flatMap(URL.init(string:)) else { return nil }
        self.init(
            id: id, url: url, sound: words.text("sound").flatMap(URL.init(string:)), agent: words.text("agent") ?? "",
            isHLS: words.text("mime") != nil || words.isOn("hls"), keeps: words.isOn("keep"), isOffline: words.isOn("offline"),
            title: words.text("title") ?? "", channel: words.text("artist") ?? "",
            artwork: words.text("artwork").flatMap(URL.init(string:)),
            start: (words.number("start") ?? 0) / 1000, duration: (words.number("duration") ?? 0) / 1000
        )
    }
}

/// Место, где Flutter показывает видео.
private final class PictureFactory: NSObject, FlutterPlatformViewFactory {
    private let player: EmbeddedPlayer

    init(_ player: EmbeddedPlayer) { self.player = player }

    func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> any FlutterPlatformView {
        MainActor.assumeIsolated { HostedView(EmbeddedPicture(player: player)) }
    }
}

/// Кнопка выбора телевизора; цвет приходит с экрана.
private final class ReceiverFactory: NSObject, FlutterPlatformViewFactory {
    private let player: EmbeddedPlayer

    init(_ player: EmbeddedPlayer) { self.player = player }

    func createArgsCodec() -> any FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

    func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> any FlutterPlatformView {
        let color = (arguments as? NSNumber)?.uint32Value ?? .max
        return MainActor.assumeIsolated {
            func part(_ shift: UInt32) -> CGFloat { CGFloat(color >> shift & 255) / 255 }
            let tint = UIColor(red: part(16), green: part(8), blue: part(0), alpha: part(24))
            return HostedView(EmbeddedRoutePicker(player: player, tint: tint))
        }
    }
}

/// Готовое окно внутри экрана Flutter.
final class HostedView: NSObject, FlutterPlatformView {
    private let content: UIView

    init(_ content: UIView) { self.content = content }

    func view() -> UIView { content }
}
