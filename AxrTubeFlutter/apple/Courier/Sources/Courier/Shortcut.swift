import Foundation
import Network

/// Быстрая дорога для большого: телефон Android открывает свою сеть Wi-Fi, имя и пароль приходят по Bluetooth, iPhone в
/// неё входит. Слова по Bluetooth: «n» — открой сеть, «N» — вот она, «J» — я в ней, «X» — не выйдет. Близнец `Shortcut.kt`.
@MainActor
final class Shortcut {
    /// Вход в сеть у каждой системы свой. [isIn] отвечает, видно ли уже телефон.
    typealias Join = (_ name: String, _ secret: String, _ isIn: @escaping () async -> Bool) async throws -> Void

    private struct Offer: Codable { var name, secret, host: String; var port: UInt16 }
    private struct Place: Codable { var host: String; var port: UInt16 }

    private let join: Join
    private var offer: Offer?, isIn = false
    private var askedAt: Date?, refusedAt: Date?
    private(set) var isJoining = false
    /// Наш адрес в сети телефона.
    var own: () -> String? = Shortcut.address
    var door: () -> NWEndpoint.Port? = { nil }
    var tell: (_ word: Character, _ text: String) -> Bool = { _, _ in false }
    /// Дорога появилась или стало ясно, что её не будет.
    var onChange: () -> Void = {}

    init(_ join: @escaping Join) { self.join = join }

    /// Куда звонить, если мы уже в сети телефона.
    var place: NWEndpoint? {
        guard isIn, let offer, own() != nil, let port = NWEndpoint.Port(rawValue: offer.port) else { return nil }
        return .hostPort(host: .init(offer.host), port: port)
    }

    /// `true` — сеть ещё может открыться, стоит подождать.
    func ask() -> Bool {
        if isJoining { return true }
        if let refusedAt, Date().timeIntervalSince(refusedAt) < 600 { return false }
        if let askedAt {
            if Date().timeIntervalSince(askedAt) < 45 { return true }
            refuse()
            return false
        }
        if tell("n", "") { askedAt = Date() }
        return true
    }

    /// Человек просит ещё раз.
    func forgive() { (askedAt, refusedAt) = (nil, nil) }

    /// Соединение по этой дороге не вышло.
    func lose() { (isIn, askedAt) = (false, nil) }

    /// Легла новая дорога Bluetooth: телефон мог не услышать, что мы уже в его сети.
    func remind() { if place != nil { report() } }

    func heard(_ word: Character, _ text: String) {
        if word == "X" { return refuse() }
        guard word == "N", !isJoining, let new = try? JSONDecoder().decode(Offer.self, from: Data(text.utf8)) else { return }
        (offer, askedAt, isJoining) = (new, nil, true)
        Task {
            do {
                try await join(new.name, new.secret) { [own] in own() == nil ? false : await Self.reach(new.host, new.port) }
                (isIn, isJoining) = (true, false)
                report()
                onChange()
            } catch {
                isJoining = false
                refuse()
                _ = tell("X", error.localizedDescription)
            }
        }
    }

    private func refuse() {
        (askedAt, refusedAt) = (nil, Date())
        onChange()
    }

    private func report() {
        guard let host = own(), let port = door()?.rawValue, let data = try? JSONEncoder().encode(Place(host: host, port: port)) else { return }
        _ = tell("J", String(decoding: data, as: UTF8.self))
    }

    /// Сеть Wi-Fi Direct у Android всегда одна и та же.
    private static func address() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for one in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let place = one?.pointee.ifa_addr, place.pointee.sa_family == UInt8(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(place, socklen_t(place.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST)
            let host = String(cString: text)
            if host.hasPrefix("192.168.49.") { return host }
        }
        return nil
    }

    /// Та же подсеть бывает и у телевизора, поэтому верим только ответившей двери.
    private static func reach(_ host: String, _ port: UInt16) async -> Bool {
        guard let port = NWEndpoint.Port(rawValue: port) else { return false }
        let link = NWConnection(host: .init(host), port: port, using: .tcp)
        defer { link.cancel() }
        link.start(queue: .main)
        for _ in 0..<30 {
            if case .ready = link.state { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}
