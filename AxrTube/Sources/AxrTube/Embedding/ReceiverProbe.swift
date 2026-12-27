import AxrTubeCore
import Foundation
import Network

private let log = AppLog(category: "AirPlay")

/// Какие приёмники на самом деле отвечают. Уснувший телевизор ещё долго числится в списке iOS:
/// его выбирают, и ничего не происходит.
enum ReceiverProbe {
    /// Имена тех, кто объявлен в сети, но на подключение не отвечает.
    static func silent() async -> [String] {
        let found = await browse(for: .seconds(2))
        return await withTaskGroup(of: String?.self) { group in
            for (name, endpoint) in found { group.addTask { await answers(name, endpoint) ? nil : name } }
            return await group.reduce(into: []) { if let name = $1 { $0.append(name) } }.sorted()
        }
    }

    private static func browse(for time: Duration) async -> [String: NWEndpoint] {
        let browser = NWBrowser(for: .bonjour(type: "_airplay._tcp", domain: nil), using: .tcp)
        browser.start(queue: .global(qos: .userInitiated))
        try? await Task.sleep(for: time)
        defer { browser.cancel() }
        return browser.browseResults.reduce(into: [:]) {
            if case .service(let name, _, _, _) = $1.endpoint { $0[name] = $1.endpoint }
        }
    }

    /// Две попытки: первая могла разбудить сетевую карту телевизора.
    private static func answers(_ name: String, _ endpoint: NWEndpoint) async -> Bool {
        for attempt in 1...2 {
            let start = Date()
            if let path = await connects(to: endpoint) {
                log.notice("[tv] «\(name)» отвечает за \(Int(Date().timeIntervalSince(start) * 1000)) мс по \(path), попытка \(attempt)")
                return true
            }
        }
        log.notice("[tv] «\(name)» виден в сети, но не отвечает")
        return false
    }

    /// По какому адресу ответил; `nil` — ни по какому. Телевизор может помнить адрес прежней сети:
    /// тогда живым остаётся только IPv6, и подключение удаётся через раз.
    private static func connects(to endpoint: NWEndpoint) async -> String? {
        let connection = NWConnection(to: endpoint, using: .tcp)
        defer { connection.cancel() }
        connection.start(queue: .global(qos: .userInitiated))
        let end = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < end, !Task.isCancelled {
            if case .ready = connection.state {
                if case .hostPort(.ipv6, _) = connection.currentPath?.remoteEndpoint { return "IPv6" }
                return "IPv4"
            }
            if case .failed = connection.state { return nil }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
}
