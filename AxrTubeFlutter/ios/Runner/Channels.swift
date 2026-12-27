import Flutter

/// Поток новостей для экрана. Пока никто не подписан, новости не нужны.
final class NewsStream: NSObject, FlutterStreamHandler {
    private var sink: FlutterEventSink?
    /// С чем подписались.
    private(set) var wish: Any?
    var onListen: (() -> Void)?
    var onCancel: (() -> Void)?

    init(_ name: String, _ registrar: any FlutterPluginRegistrar) {
        super.init()
        FlutterEventChannel(name: name, binaryMessenger: registrar.messenger()).setStreamHandler(self)
    }

    func say(_ news: Any) { sink?(news) }
    func fail(_ reason: String) { sink?(FlutterError(code: "news", message: reason, details: nil)) }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        wish = arguments
        onListen?()
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        onCancel?()
        return nil
    }
}

/// Именованные значения команды.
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
