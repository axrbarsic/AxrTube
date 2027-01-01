import dnssd
import Foundation
import Network

/// Объявляет это устройство и слышит свои же рядом: по домашней сети или напрямую.
@MainActor
final class Radio {
    /// Служба та же, что у соседей: новую macOS не признаёт, пока Mac не перезагрузят. Отличаемся началом имени.
    private static let kind = "_axrtube._tcp", sign = "file-"

    private let me: String, name: String, secret: Secret
    private var listener: NWListener?, browser: NWBrowser?
    /// Сколько раз подряд не вышло слушать.
    private var failures = 0
    private(set) var peers: [String: (peer: Peer, place: NWEndpoint)] = [:]
    /// Дверь, в которую стучат.
    var port: NWEndpoint.Port? { listener?.port }
    var onPeers: () -> Void = {}
    var onCall: (NWConnection) -> Void = { _ in }
    /// Система не пускает в сеть; `nil` — всё хорошо.
    var onProblem: (String?) -> Void = { _ in }

    init(me: String, name: String, secret: Secret) { (self.me, self.name, self.secret) = (me, name, secret) }

    func start() {
        listen()
        browse()
    }

    func stop() {
        listener?.cancel()
        browser?.cancel()
        (listener, browser) = (nil, nil)
        peers = [:]
    }

    private func listen() {
        let listener: NWListener
        do { listener = try NWListener(using: Secret.road()) } catch { return onProblem("Не могу принимать файлы: \(error.localizedDescription)") }
        self.listener = listener
        // Ни имени человека, ни аккаунта в объявлении нет.
        listener.service = NWListener.Service(name: Self.sign + me, type: Self.kind, txtRecord: NWTXTRecord(["k": name, "t": secret.tag(me)]))
        listener.newConnectionHandler = { [weak self] link in Task { @MainActor in self?.onCall(link) } }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self, self.listener === listener else { return }
                if case .ready = state {
                    if self.failures > 1 { self.onProblem(nil) }
                    self.failures = 0
                }
                guard case .failed(let error) = state else { return }
                // Пока приложение спало, система закрыла дверь. Это обычное дело: сначала молча открываем снова.
                self.failures += 1
                if self.failures > 1 { self.onProblem(Self.words(error)) }
                self.listener = nil
                try? await Task.sleep(for: .seconds(2))
                if self.listener == nil, self.browser != nil { self.listen() }
            }
        }
        listener.start(queue: .main)
    }

    /// После обновления приложения система может ещё помнить прежний список его служб.
    private static func words(_ error: NWError) -> String {
        if case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_NoAuth) {
            return "Система ещё не узнала о передаче файлов. Перезагрузите это устройство один раз"
        }
        return "Не могу принимать файлы: \(error.localizedDescription)"
    }

    private func browse() {
        let wide = NWParameters()
        wide.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.kind, domain: nil), using: wide)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] found, _ in Task { @MainActor in self?.found(found) } }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            Task { @MainActor in
                guard let self, self.browser === browser else { return }
                switch state {
                case .ready: self.onProblem(nil)
                case .waiting: self.onProblem("Разрешите AxrTube локальную сеть в настройках системы")
                case .failed:
                    try? await Task.sleep(for: .seconds(2))
                    if self.browser === browser { self.browse() }
                default: break
                }
            }
        }
        browser.start(queue: .main)
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        peers = [:]
        for result in results {
            guard case .service(let name, _, _, _) = result.endpoint, name.hasPrefix(Self.sign), case .bonjour(let about) = result.metadata,
                  case let id = String(name.dropFirst(Self.sign.count)), id != me, about["t"] == secret.tag(id) else { continue }
            peers[id] = (Peer(id: id, name: about["k"] ?? "Устройство"), result.endpoint)
        }
        onPeers()
    }
}
