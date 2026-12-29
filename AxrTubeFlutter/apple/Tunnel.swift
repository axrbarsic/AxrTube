import Darwin

/// Идёт ли интернет через VPN. Туннели `utun` есть у системы и без всякого VPN, поэтому смотрим не на их список,
/// а на дорогу: с какого адреса ушли бы наши данные и чей это адрес. Сами данные при этом не уходят.
enum Tunnel {
    /// По адресу из каждой половины интернета: VPN часто забирает их двумя отдельными дорогами.
    private static let probes = ["1.1.1.1", "193.0.0.1"]
    private static let kinds = ["utun", "ipsec", "ppp", "tun", "tap"]

    /// Имя туннеля, через который идёт весь интернет; `nil` — VPN выключен или забрал не всё.
    static var current: String? {
        let owners = owners()
        let roads = Set(probes.map { source(to: $0).flatMap { owners[$0] } })
        guard roads.count == 1, let road = roads.first ?? nil, kinds.contains(where: road.hasPrefix) else { return nil }
        return road
    }

    private static func source(to address: String) -> in_addr_t? {
        var place = sockaddr_in()
        place.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        place.sin_family = sa_family_t(AF_INET)
        place.sin_port = in_port_t(443).bigEndian
        guard inet_pton(AF_INET, address, &place.sin_addr) == 1 else { return nil }
        // UDP при соединении ничего не отправляет, система только выбирает дорогу.
        let line = socket(AF_INET, SOCK_DGRAM, 0)
        guard line >= 0 else { return nil }
        defer { close(line) }
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isReady = withUnsafePointer(to: &place) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(line, $0, size) }
        }
        guard isReady == 0 else { return nil }
        let isKnown = withUnsafeMutablePointer(to: &place) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(line, $0, &size) }
        }
        return isKnown == 0 ? place.sin_addr.s_addr : nil
    }

    /// Чей какой адрес. Один адрес на двух интерфейсах ничего не доказывает: такой пропускаем.
    private static func owners() -> [in_addr_t: String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [:] }
        defer { freeifaddrs(list) }
        var owners: [in_addr_t: String] = [:], doubtful: Set<in_addr_t> = []
        for one in sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap(\.self) {
            guard let about = one.pointee.ifa_addr, about.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let address = about.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            let name = String(cString: one.pointee.ifa_name)
            if let known = owners[address], known != name { doubtful.insert(address) }
            owners[address] = name
        }
        return owners.filter { !doubtful.contains($0.key) }
    }
}
