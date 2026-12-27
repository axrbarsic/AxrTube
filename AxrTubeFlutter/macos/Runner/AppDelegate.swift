import Cocoa
import CryptoKit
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

/// То, что знает только система: папка, место, связка ключей, выбор файла.
final class DeviceBridge {
    static let shared = DeviceBridge()

    private var activity: NSObjectProtocol?
    private var child: pid_t?

    func obey(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let text = call.arguments as? String, words = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "folder": result(Self.folder.path)
        case "freeSpace":
            let values = try? Self.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            result(Int(values?.volumeAvailableCapacityForImportantUsage ?? 0))
        case "readSecret": result(Secrets.read(text ?? ""))
        case "writeSecret":
            Secrets.write(words["name"] as? String ?? "", words["value"] as? String)
            result(nil)
        case "sha256": result(SHA256.hash(data: Data((text ?? "").utf8)).map { String(format: "%02x", $0) }.joined())
        case "keepAlive":
            keepAwake(call.arguments as? Bool ?? false)
            result(nil)
        case "openPage":
            if let page = text.flatMap(URL.init(string:)) { NSWorkspace.shared.open(page) }
            result(nil)
        case "child":
            child = (call.arguments as? NSNumber)?.int32Value
            result(nil)
        case "pickFilm":
            let panel = NSOpenPanel()
            panel.message = "Фильм или файл .torrent"
            panel.begin { result($0 == .OK ? panel.url?.path : nil) }
        default: result(FlutterMethodNotImplemented)
        }
    }

    /// Пока телевизор читает фильм, Mac не засыпает; экран при этом может погаснуть.
    private func keepAwake(_ isNeeded: Bool) {
        if isNeeded, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Фильм идёт на телевизоре"
            )
        } else if !isNeeded, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    /// Движок торрентов не должен пережить приложение.
    func stopChild() {
        if let child { kill(child, SIGTERM) }
    }

    private static let folder: URL = {
        let folder = URL.applicationSupportDirectory.appending(path: "app.axrtube.mac")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()
}

private enum Secrets {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "axrtube.mac", kSecAttrAccount as String: name]
    }

    static func read(_ name: String) -> String? {
        var item: CFTypeRef?
        let request = query(name).merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess else { return nil }
        return (item as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    static func write(_ name: String, _ value: String?) {
        SecItemDelete(query(name) as CFDictionary)
        guard let value else { return }
        SecItemAdd(query(name).merging([kSecValueData as String: Data(value.utf8)]) { $1 } as CFDictionary, nil)
    }
}
