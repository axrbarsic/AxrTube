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
