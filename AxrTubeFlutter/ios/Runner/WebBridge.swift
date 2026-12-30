import Flutter
import UIKit
import WebStage

/// Встроенный браузер: окна для экрана Flutter и общая просьба забыть входы.
@MainActor
final class WebBridge {
    init(_ registrar: any FlutterPluginRegistrar) {
        registrar.register(WebFactory(registrar.messenger()), withId: "axrtube/web")
        FlutterMethodChannel(name: "axrtube/web", binaryMessenger: registrar.messenger()).setMethodCallHandler { call, result in
            guard ["forget", "shield"].contains(call.method) else { return result(FlutterMethodNotImplemented) }
            Task { @MainActor in
                if call.method == "shield" { return result(await WebShield.shared.prepare(folder: call.arguments as? String ?? "")) }
                await WebWindow.forget()
                result(nil)
            }
        }
    }
}

private final class WebFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: any FlutterBinaryMessenger

    init(_ messenger: any FlutterBinaryMessenger) { self.messenger = messenger }

    func createArgsCodec() -> any FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

    func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> any FlutterPlatformView {
        MainActor.assumeIsolated { WebPlace(FlutterMethodChannel(name: "axrtube/web/\(id)", binaryMessenger: messenger), Words(arguments)) }
    }
}

/// Место окна на экране. Новости ждут, пока экран не начнёт слушать.
@MainActor
private final class WebPlace: NSObject, @preconcurrency FlutterPlatformView {
    private let channel: FlutterMethodChannel
    private var window: WebWindow?
    private var early: [(String, Any?)]? = []

    init(_ channel: FlutterMethodChannel, _ about: Words) {
        self.channel = channel
        super.init()
        window = WebWindow(url: about.text("url") ?? "", style: about.text("style") ?? "", resumes: about.isOn("resumes"), watcher: about.text("watcher") ?? "",
                           guard: about.text("guard") ?? "", shield: ["on": about.map("shield").isOn("on"), "open": about.map("shield").texts("open")]) { [weak self] in
            self?.say($0, $1)
        }
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { return result(nil) }
            if call.method == "hear" { listen() } else if window?.obey(call.method, call.arguments) != true { return result(FlutterMethodNotImplemented) }
            result(nil)
        }
    }

    func view() -> UIView { window?.page ?? UIView() }

    private func listen() {
        let waiting = early ?? []
        early = nil
        waiting.forEach { say($0.0, $0.1) }
    }

    private func say(_ what: String, _ about: Any?) {
        guard early == nil else { early?.append((what, about)); return }
        channel.invokeMethod(what, arguments: (about as? Data).map(FlutterStandardTypedData.init(bytes:)) ?? about)
    }

    deinit {
        let (channel, window) = (channel, window)
        Task { @MainActor in
            channel.setMethodCallHandler(nil)
            window?.close()
        }
    }
}
