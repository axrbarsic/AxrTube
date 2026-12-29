import FilmStage
import Flutter
import TorrentEngine
import UIKit

/// То, что для фильмов и торрентов умеет только iPhone: движок внутри приложения, горящий экран, закачка в свёрнутом
/// приложении и вход в маленькую сеть телевизора.
@MainActor
final class IphoneBridge {
    private let work = LongWork()
    private let guest = TvGuest()

    init(_ messenger: any FlutterBinaryMessenger) {
        FilmPlayer.hasData = { TorrentEngine.isEnough }
        FlutterMethodChannel(name: "axrtube/engine", binaryMessenger: messenger).setMethodCallHandler { call, result in
            Task { @MainActor in result(await Self.run(call)) }
        }
        FlutterMethodChannel(name: "axrtube/iphone", binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
            Task { @MainActor in result(await self?.obey(call)) }
        }
    }

    private static func run(_ call: FlutterMethodCall) async -> Any? {
        let words = Words(call.arguments)
        switch call.method {
        case "start":
            do {
                try await TorrentEngine.start(
                    films: words.text("films") ?? "", state: words.text("state") ?? "",
                    port: UInt16(words.number("port") ?? 0), pass: words.text("pass") ?? "", upload: UInt32(words.number("upload") ?? 0),
                    net: words.text("net") ?? "none"
                )
                return nil
            } catch {
                return FlutterError(code: "engine", message: (error as? TorrentEngine.Problem)?.text ?? "\(error)", details: nil)
            }
        case "stop":
            await TorrentEngine.stop()
            return nil
        default: return FlutterMethodNotImplemented
        }
    }

    private func obey(_ call: FlutterMethodCall) async -> Any? {
        let words = Words(call.arguments)
        switch call.method {
        case "hold": ScreenHold.set(words.text("why") ?? "", words.isOn("on"))
        case "work": work.keep(words.text("title") ?? "", words.text("detail") ?? "", words.number("part") ?? 0)
        case "rest": work.finish()
        case "join":
            do {
                return try await guest.join(words.text("name") ?? "", words.text("secret") ?? "")
            } catch {
                return FlutterError(code: "wifi", message: (error as? TvGuest.Refusal)?.text ?? "\(error)", details: nil)
            }
        case "leave": guest.stop()
        default: return FlutterMethodNotImplemented
        }
        return nil
    }
}
