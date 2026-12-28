import AxrTube
import Cocoa
import FilmStage
import FlutterMacOS

/// Команды экрана плееру и обратно. На Mac плееров два: ролики YouTube играет тот же, что на iPhone, а фильмы
/// из файлов и торрентов — свой. Экраны разницы не видят.
@MainActor
final class PlayerBridge {
    private let player = EmbeddedPlayer()
    private let film = FilmPlayer()
    private let news: NewsStream
    private var isFilm = false

    init(_ registrar: any FlutterPluginRegistrar, _ news: NewsStream) {
        self.news = news
        let commands = FlutterMethodChannel(name: "axrtube/player", binaryMessenger: registrar.messenger)
        player.onTurn = { commands.invokeMethod("turn", arguments: $0 ? "next" : "previous") }
        player.onReport = { [weak self] news in
            guard let self, !isFilm else { return }
            var news = news
            news["kept"] = (news["kept"] as? [Double]).map(FlutterStandardTypedData.init(doubles:))
            self.news.say(news)
        }
        film.onReport = { [weak self] news in
            if let self, isFilm { self.news.say(news) }
        }
        film.onTurn = { [weak self] in self?.announce() }
        news.onListen = { [weak self] in
            guard let self else { return }
            isFilm ? film.repeatReport() : player.repeatReport()
        }
        commands.setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated { self?.obey(call, result) }
        }
        registrar.register(PictureFactory(player, film), withId: "axrtube/video")
        registrar.register(ReceiverFactory(player), withId: "axrtube/receivers")
    }

    func float() -> Bool { !isFilm && player.float() }

    private func obey(_ call: FlutterMethodCall, _ result: FlutterResult) {
        let value = call.arguments as? NSNumber, text = call.arguments as? String
        switch call.method {
        case "open":
            guard let source = EmbeddedSource(Words(call.arguments)) else {
                return result(FlutterError(code: "no_url", message: "Нет адреса ролика", details: nil))
            }
            open(source)
        case "toggle": isFilm ? film.toggle() : player.toggle()
        case "stop": stop()
        case "seek":
            let place = (value?.doubleValue ?? 0) / 1000
            isFilm ? film.seek(to: place) : player.seek(to: place)
        case "speed":
            film.setSpeed(value?.doubleValue ?? 1)
            player.setSpeed(value?.doubleValue ?? 1)
        case "quality": player.setQuality(value?.intValue)
        case "receiver": player.retryReceiver()
        case "receivers": return result(false)
        case "sound": isFilm ? film.setSound(text) : player.setSound(text)
        case "words": film.setWords(text.flatMap { Int($0.dropFirst()) } ?? -1)
        default: return result(FlutterMethodNotImplemented)
        }
        result(nil)
    }

    private func open(_ source: EmbeddedSource) {
        guard source.id.hasPrefix("film-") else {
            leaveFilm()
            return player.open(source)
        }
        isFilm = true
        player.stop()
        player.standIn = film
        film.open(id: source.id, link: source.url, title: source.title, start: source.start, duration: source.duration)
        announce()
    }

    private func stop() {
        // Экран должен узнать, что фильм закрыт, раньше, чем плеер сменится.
        if isFilm { film.stop() }
        leaveFilm()
        player.stop()
    }

    private func leaveFilm() {
        guard isFilm else { return }
        isFilm = false
        player.standIn = nil
        film.stop()
    }

    private func announce() {
        guard isFilm, let id = film.id else { return }
        player.announce(id: id, title: film.title, elapsed: film.time, rate: film.rate, duration: film.duration)
    }
}

extension FilmPlayer: @retroactive EmbeddedStandIn {}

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
