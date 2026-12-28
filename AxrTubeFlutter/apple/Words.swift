import AxrTube
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

/// Именованные значения команды. Общее для iPhone и Mac.
struct Words {
    private let map: [String: Any]

    init(_ arguments: Any?) { map = arguments as? [String: Any] ?? [:] }

    func text(_ name: String) -> String? { map[name] as? String }
    func isOn(_ name: String) -> Bool { map[name] as? Bool ?? false }
    func number(_ name: String) -> Double? { (map[name] as? NSNumber)?.doubleValue }
    func map(_ name: String) -> Words { Words(map[name]) }
    func list(_ name: String) -> [Words]? { (map[name] as? [Any])?.map(Words.init) }
    func texts(_ name: String) -> [String] { map[name] as? [String] ?? [] }
    func numbers(_ name: String) -> [Double]? { (map[name] as? FlutterStandardTypedData)?.doubles }
    func has(_ name: String) -> Bool { map[name] != nil }
}

extension FlutterStandardTypedData {
    var doubles: [Double] { data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) } }

    convenience init(doubles: [Double]) {
        self.init(float64: doubles.withUnsafeBufferPointer { Data(buffer: $0) })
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

/// Кэш просмотра для экранов: сколько занято, предел, очистка и следующий ролик заранее.
@MainActor
final class StreamBridge {
    init(_ messenger: any FlutterBinaryMessenger) {
        FlutterMethodChannel(name: "axrtube/streams", binaryMessenger: messenger).setMethodCallHandler { call, result in
            Task { @MainActor in result(await Self.answer(call)) }
        }
    }

    private static func answer(_ call: FlutterMethodCall) async -> Any? {
        switch call.method {
        case "size": return await EmbeddedStreams.size()
        case "has": return await EmbeddedStreams.has(call.arguments as? String ?? "")
        case "isWhole":
            let asked = Words(call.arguments)
            return await EmbeddedStreams.isWhole(asked.text("id") ?? "", sound: asked.isOn("sound"))
        case "limit": await EmbeddedStreams.setLimit(megabytes: (call.arguments as? NSNumber)?.intValue ?? 4096)
        case "clear": await EmbeddedStreams.clear()
        case "prepare":
            guard var source = EmbeddedSource(Words(call.arguments)) else { return nil }
            source.keeps = true
            // Ответ сразу: минута ролика качается долго, а экрану ждать её незачем.
            Task { [source] in await EmbeddedStreams.prepare(source, maxHeight: nil) }
        default: return FlutterMethodNotImplemented
        }
        return nil
    }
}
