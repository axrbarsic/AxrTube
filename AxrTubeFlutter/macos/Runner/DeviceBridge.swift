import Cocoa
import CryptoKit
import FlutterMacOS

/// То, что знает только система: папка, место, связка ключей, выбор файла.
@MainActor
final class DeviceBridge {
    static let shared = DeviceBridge()

    weak var player: PlayerBridge?
    private let sheets = SystemSheets()
    private var activity: NSObjectProtocol?
    private var child: pid_t?

    func obey(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let text = call.arguments as? String, words = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "folder": result(Self.folder.path)
        case "freeSpace":
            let values = try? Self.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            result(Int(values?.volumeAvailableCapacityForImportantUsage ?? 0))
        case "footprint": result(nil)
        case "readSecret": result(Secrets.read(text ?? ""))
        case "writeSecret":
            Secrets.write(words["name"] as? String ?? "", words["value"] as? String)
            result(nil)
        case "sha256": result(SHA256.hash(data: Data((text ?? "").utf8)).map { String(format: "%02x", $0) }.joined())
        case "keepAlive":
            keepAwake(call.arguments as? Bool ?? false)
            result(nil)
        case "isUnmetered": result(true)
        case "tunnel": result(Tunnel.current)
        // Экран не гасит сам плеер, а в окошко видео на Mac уходит только по кнопке.
        case "keepScreenOn", "allowFloating": result(nil)
        case "float": result(player?.float() ?? false)
        case "exits": result([Any]())
        case "share":
            sheets.share([text ?? ""])
            result(nil)
        case "shareFiles":
            sheets.share((call.arguments as? [String] ?? []).map(URL.init(fileURLWithPath:)))
            result(nil)
        case "save": sheets.save(words["text"] as? String ?? "", name: words["name"] as? String ?? "AxrTube.txt") { result($0) }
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

/// Системные окна «Поделиться» и «Сохранить».
@MainActor
private final class SystemSheets {
    /// Список появляется там, где нажали.
    func share(_ things: [Any]) {
        guard let window = NSApp.keyWindow, let view = window.contentView else { return }
        let place = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        NSSharingServicePicker(items: things).show(relativeTo: NSRect(origin: place, size: .zero).insetBy(dx: -1, dy: -1), of: view, preferredEdge: .minY)
    }

    func save(_ text: String, name: String, _ done: @escaping (Bool) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return done(false) }
            done((try? text.write(to: url, atomically: true, encoding: .utf8)) != nil)
        }
    }
}
