import AxrTube
import CryptoKit
import FilmStage
import Flutter
import Network

/// То, что знает только система: папка приложения, свободное место, сеть, защищённое хранилище.
@MainActor
final class DeviceBridge {
    private let player: EmbeddedPlayer
    private let floating: NewsStream
    private let network = NWPathMonitor()
    private let sheets = SystemSheets()
    private var background = UIBackgroundTaskIdentifier.invalid

    init(_ registrar: any FlutterPluginRegistrar, _ player: EmbeddedPlayer) {
        self.player = player
        Gifts.shared.connect(registrar)
        // Окошко рисует сама система, приложение под ним остаётся обычным: сообщать экранам нечего.
        floating = NewsStream("axrtube/floating", registrar)
        network.start(queue: .global(qos: .utility))
        let channel = FlutterMethodChannel(name: "axrtube/device", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated { self?.obey(call, result) }
        }
    }

    private func obey(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let text = call.arguments as? String, words = Words(call.arguments)
        switch call.method {
        case "folder": result(Self.folder.path)
        case "freeSpace": result(Self.freeSpace)
        case "footprint": DiskUse.measure(films: Self.folder.appending(path: "films")) { result($0) }
        case "isUnmetered":
            let path = network.currentPath
            result(path.status == .satisfied && !path.isExpensive && !path.isConstrained)
        case "tunnel": result(Tunnel.current)
        case "readSecret": result(Secrets.read(text ?? ""))
        case "writeSecret":
            Secrets.write(words.text("name") ?? "", words.text("value"))
            result(nil)
        case "sha256": result(SHA256.hash(data: Data((text ?? "").utf8)).map { String(format: "%02x", $0) }.joined())
        case "keepAlive":
            keepAlive(call.arguments as? Bool ?? false)
            result(nil)
        case "keepScreenOn":
            // Экран держат двое: плеер YouTube и фильмы с закачками. Знать должны оба, иначе пауза его погасит.
            ScreenWake.setAlways(call.arguments as? Bool ?? false)
            ScreenHold.set("open", call.arguments as? Bool ?? false)
            result(nil)
        case "allowFloating":
            player.allowFloating(call.arguments is NSNumber)
            result(nil)
        case "float": result(player.float())
        case "openPage":
            if let page = text.flatMap(URL.init(string:)) { UIApplication.shared.open(page) }
            result(nil)
        case "exits":
            let seen = (call.arguments as? NSNumber)?.intValue ?? 0
            result(EmbeddedPlayer.lastFall.flatMap { $0.at > seen ? [["at": $0.at, "reason": $0.reason]] : nil } ?? [])
        case "share":
            sheets.share([text ?? ""])
            result(nil)
        case "shareFiles":
            sheets.share((call.arguments as? [String] ?? []).map(URL.init(fileURLWithPath:)))
            result(nil)
        case "save": sheets.save(words.text("text") ?? "", name: words.text("name") ?? "AxrTube.txt") { result($0) }
        default: result(FlutterMethodNotImplemented)
        }
    }

    /// Не «Документы»: содержимое не должно попадать в «Файлы» и в резервную копию.
    private static let folder: URL = {
        var folder = URL.applicationSupportDirectory.appending(path: "flutter")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
    }()

    private static var freeSpace: Int {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int(values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    /// iOS даёт свёрнутому приложению около полминуты; начатое продолжится, когда его откроют.
    private func keepAlive(_ isNeeded: Bool) {
        if isNeeded, background == .invalid {
            background = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.keepAlive(false) }
            }
        } else if !isNeeded, background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }
}

/// Связка ключей: только этот телефон, без резервных копий.
private enum Secrets {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "axrtube.flutter", kSecAttrAccount as String: name]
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
        let entry = query(name).merging([
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(entry as CFDictionary, nil)
    }
}
