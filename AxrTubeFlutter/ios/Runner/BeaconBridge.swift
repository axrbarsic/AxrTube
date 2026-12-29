import Flutter

/// Голос в домашней сети: объявляет порт приложения и называет адреса таких же приложений рядом.
@MainActor
final class BeaconBridge: NSObject {
    private static let kind = "_axrtube._tcp."
    private let news: NewsStream
    private let browser = NetServiceBrowser()
    private var own: NetService?
    private var found: [NetService] = []

    init(_ registrar: any FlutterPluginRegistrar) {
        news = NewsStream("axrtube/beacon", registrar)
        super.init()
        browser.delegate = self
        news.onListen = { [weak self] in MainActor.assumeIsolated { self?.shine() } }
        news.onCancel = { [weak self] in MainActor.assumeIsolated { self?.fade() } }
    }

    private func shine() {
        guard let port = news.wish as? NSNumber else { return }
        // Имя случайное: ни телефон, ни человека оно не называет.
        let own = NetService(domain: "local.", type: Self.kind, name: UUID().uuidString, port: port.int32Value)
        own.publish()
        self.own = own
        browser.searchForServices(ofType: Self.kind, inDomain: "local.")
    }

    private func fade() {
        browser.stop()
        found.forEach { $0.stop() }
        found = []
        own?.stop()
        own = nil
    }

    private func resolved(_ service: NetService) {
        defer { found.removeAll { $0 === service } }
        guard service.name != own?.name, let host = service.addresses?.lazy.compactMap(Self.host).first else { return }
        news.say(["host": host, "port": service.port])
    }

    /// Адрес четвёртой версии: его слушает сосед.
    private nonisolated static func host(_ address: Data) -> String? {
        address.withUnsafeBytes { bytes in
            guard bytes.count >= MemoryLayout<sockaddr_in>.size else { return nil }
            var place = bytes.loadUnaligned(as: sockaddr_in.self)
            guard place.sin_family == sa_family_t(AF_INET) else { return nil }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &place.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
            return String(cString: text)
        }
    }
}

extension BeaconBridge: @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        // Так себя зовёт передача файлов: у неё свой разговор.
        guard !service.name.hasPrefix("file-") else { return }
        found.append(service)
        service.delegate = self
        service.resolve(withTimeout: 10)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        news.fail("Поиск не начался: \(errorDict)")
    }

    func netServiceDidResolveAddress(_ sender: NetService) { resolved(sender) }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        found.removeAll { $0 === sender }
    }
}
