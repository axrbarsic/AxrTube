import Cocoa
import FlutterMacOS

/// Главное окно. Фильм можно бросить в любое его место.
final class MainFlutterWindow: NSWindow {
    private var beacon: Beacon?

    override func awakeFromNib() {
        let screen = FlutterViewController()
        contentViewController = screen
        setContentSize(NSSize(width: 980, height: 700))
        contentMinSize = NSSize(width: 760, height: 520)
        center()
        title = "AxrTube"
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        styleMask.insert(.fullSizeContentView)
        backgroundColor = .black
        isReleasedWhenClosed = false

        let messenger = screen.engine.binaryMessenger
        FlutterMethodChannel(name: "axrtube/device", binaryMessenger: messenger)
            .setMethodCallHandler { DeviceBridge.shared.obey($0, $1) }
        FlutterEventChannel(name: "axrtube/gifts", binaryMessenger: messenger).setStreamHandler(gifts)
        let found = NewsStream()
        FlutterEventChannel(name: "axrtube/beacon", binaryMessenger: messenger).setStreamHandler(found)
        beacon = Beacon(found)

        registerForDraggedTypes([.fileURL, .URL, .string])
        super.awakeFromNib()
    }

    private var gifts: NewsStream? { (NSApp.delegate as? AppDelegate)?.gifts }

    @objc func draggingEntered(_: any NSDraggingInfo) -> NSDragOperation { .copy }

    @objc func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        if let url = (board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first {
            gifts?.say(url.isFileURL ? url.path : url.absoluteString)
        } else if let text = board.string(forType: .string) {
            gifts?.say(text)
        } else {
            return false
        }
        return true
    }
}

/// Слушает, какие AxrTube объявились в домашней сети. Сам Mac себя не объявляет.
final class Beacon: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let news: NewsStream
    private let browser = NetServiceBrowser()
    private var found: [NetService] = []

    init(_ news: NewsStream) {
        self.news = news
        super.init()
        browser.delegate = self
        news.onListen = { [weak self] in self?.browser.searchForServices(ofType: "_axrtube._tcp.", inDomain: "local.") }
        news.onCancel = { [weak self] in self?.browser.stop() }
    }

    func netServiceBrowser(_: NetServiceBrowser, didFind service: NetService, moreComing _: Bool) {
        found.append(service)
        service.delegate = self
        service.resolve(withTimeout: 10)
    }

    func netServiceBrowser(_: NetServiceBrowser, didRemove service: NetService, moreComing _: Bool) {
        found.removeAll { $0 == service }
    }

    /// Все адреса: по какому из них роутер пропустит, заранее не узнать.
    func netServiceDidResolveAddress(_ sender: NetService) {
        for address in sender.addresses ?? [] {
            if let host = Self.host(address) { news.say(["host": host, "port": sender.port]) }
        }
    }

    /// Вместе с именем подключения: без него местный адрес IPv6 ничего не значит.
    private static func host(_ address: Data) -> String? {
        var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let code = address.withUnsafeBytes { bytes -> Int32 in
            guard let place = bytes.baseAddress?.assumingMemoryBound(to: sockaddr.self) else { return -1 }
            return getnameinfo(place, socklen_t(address.count), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST)
        }
        return code == 0 ? String(cString: text) : nil
    }
}
