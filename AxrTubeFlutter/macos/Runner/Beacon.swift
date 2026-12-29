import Cocoa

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
        // Так себя зовёт передача файлов: у неё свой разговор.
        guard !service.name.hasPrefix("file-") else { return }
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
