import Cocoa
import FlutterMacOS

/// Окно можно закрыть, а фильм на телевизоре продолжится: приложение остаётся в Dock.
@main
final class AppDelegate: FlutterAppDelegate {
    let gifts = NewsStream()

    override func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }
    override func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool { true }

    override func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        mainFlutterWindow?.makeKeyAndOrderFront(nil)
        return true
    }

    /// Файл из Finder или ссылка magnet из браузера.
    override func application(_: NSApplication, open urls: [URL]) {
        mainFlutterWindow?.makeKeyAndOrderFront(nil)
        for url in urls { gifts.say(url.isFileURL ? url.path : url.absoluteString) }
    }

    override func applicationWillTerminate(_: Notification) { DeviceBridge.shared.stopChild() }
}

/// Поток новостей для окна. Что случилось раньше, чем окно начало слушать, оно получит, как только начнёт.
final class NewsStream: NSObject, FlutterStreamHandler {
    private var sink: FlutterEventSink?
    private var waiting: [Any] = []
    var onListen: (() -> Void)?
    var onCancel: (() -> Void)?

    func say(_ news: Any) {
        if let sink { sink(news) } else { waiting.append(news) }
    }

    func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        waiting.forEach(events)
        waiting = []
        onListen?()
        return nil
    }

    func onCancel(withArguments _: Any?) -> FlutterError? {
        sink = nil
        onCancel?()
        return nil
    }
}
