import AxrTube
import FilmStage
import Flutter

/// Плееры и их места на экране iPhone.
@MainActor
final class PlayerBridge {
    private let stage: PlayerStage

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        stage = PlayerStage(registrar.messenger(), player, NewsStream("axrtube/player/state", registrar))
        registrar.register(PictureFactory(player, stage.film), withId: "axrtube/video")
        registrar.register(ReceiverFactory(player), withId: "axrtube/receivers")
    }

    func float() -> Bool { stage.float() }
}

/// Место, где Flutter показывает видео.
private final class PictureFactory: NSObject, FlutterPlatformViewFactory {
    private let player: EmbeddedPlayer
    private let film: FilmPlayer

    init(_ player: EmbeddedPlayer, _ film: FilmPlayer) { (self.player, self.film) = (player, film) }

    func createArgsCodec() -> any FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

    func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> any FlutterPlatformView {
        let isFilm = (arguments as? NSNumber)?.intValue == FilmPlayer.texture
        return MainActor.assumeIsolated { HostedView(isFilm ? FilmPlace(film) : EmbeddedPicture(player: player)) }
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
