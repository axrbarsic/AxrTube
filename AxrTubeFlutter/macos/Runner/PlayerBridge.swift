import AxrTube
import Cocoa
import FilmStage
import FlutterMacOS

/// Плееры и их места на экране Mac.
@MainActor
final class PlayerBridge {
    private let stage: PlayerStage

    init(_ registrar: any FlutterPluginRegistrar, _ news: NewsStream) {
        stage = PlayerStage(registrar.messenger, EmbeddedPlayer(), news)
        registrar.register(PictureFactory(stage.player, stage.film), withId: "axrtube/video")
        registrar.register(ReceiverFactory(stage.player), withId: "axrtube/receivers")
    }

    func float() -> Bool { stage.float() }
}

/// Место, где Flutter показывает видео.
private final class PictureFactory: NSObject, FlutterPlatformViewFactory {
    private let player: EmbeddedPlayer
    private let film: FilmPlayer

    init(_ player: EmbeddedPlayer, _ film: FilmPlayer) { (self.player, self.film) = (player, film) }

    func createArgsCodec() -> (any FlutterMessageCodec & NSObjectProtocol)? { FlutterStandardMessageCodec.sharedInstance() }

    func create(withViewIdentifier _: Int64, arguments: Any?) -> NSView {
        let isFilm = (arguments as? NSNumber)?.intValue == FilmPlayer.texture
        return MainActor.assumeIsolated { isFilm ? FilmPlace(film) : EmbeddedPicture(player: player) }
    }
}

/// Кнопка AirPlay; цвет приходит с экрана.
private final class ReceiverFactory: NSObject, FlutterPlatformViewFactory {
    private let player: EmbeddedPlayer

    init(_ player: EmbeddedPlayer) { self.player = player }

    func createArgsCodec() -> (any FlutterMessageCodec & NSObjectProtocol)? { FlutterStandardMessageCodec.sharedInstance() }

    func create(withViewIdentifier _: Int64, arguments: Any?) -> NSView {
        let color = (arguments as? NSNumber)?.uint32Value ?? .max
        func part(_ shift: UInt32) -> CGFloat { CGFloat(color >> shift & 255) / 255 }
        let tint = NSColor(red: part(16), green: part(8), blue: part(0), alpha: part(24))
        return MainActor.assumeIsolated { EmbeddedRoutePicker(player: player, tint: tint) }
    }
}
