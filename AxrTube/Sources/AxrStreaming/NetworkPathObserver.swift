import Foundation
import Network
import os

/// Можно ли качать по Wi-Fi не считая мегабайты.
public enum WiFiState: Equatable, Sendable {
    case free
    /// Для этой сети в iPhone включена «Экономия данных».
    case saving
    /// Раздача с телефона или другая сеть, которую iPhone считает платной.
    case hotspot
    case none
}

/// Process-wide "is there a usable network path" flag.
public final class NetworkPathObserver: Sendable {
    public static let shared = NetworkPathObserver()
    public static let didChange = Notification.Name("axr.network.changed")

    private let monitor = NWPathMonitor()
    /// Следит за самим Wi-Fi: iPhone может пустить приложение по сотовой, хотя Wi-Fi подключён.
    private let wifiMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private let state = OSAllocatedUnfairLock(initialState: (available: true, mobile: false))
    private let wifiState = OSAllocatedUnfairLock(initialState: WiFiState.none)

    private init() {
        let queue = DispatchQueue(label: "axrtube.network-path", qos: .utility)
        monitor.pathUpdateHandler = { [state] path in
            state.withLock {
                $0 = (path.status == .satisfied, path.isExpensive || path.isConstrained)
            }
            Self.note(path, "path")
        }
        wifiMonitor.pathUpdateHandler = { [wifiState] path in
            let now: WiFiState = path.status != .satisfied ? .none : path.isConstrained ? .saving : path.isExpensive ? .hotspot : .free
            wifiState.withLock { $0 = now }
            Self.note(path, "wifi")
        }
        monitor.start(queue: queue)
        wifiMonitor.start(queue: queue)
    }

    private static func note(_ path: NWPath, _ name: String) {
        let kinds = [(NWInterface.InterfaceType.wifi, "wifi"), (.cellular, "cellular"), (.other, "other")]
            .filter { path.usesInterfaceType($0.0) }.map(\.1).joined(separator: ",")
        Logger(subsystem: appSubsystem, category: "Network").notice("""
            [\(name, privacy: .public)] ok=\(path.status == .satisfied) \(kinds, privacy: .public) \
            expensive=\(path.isExpensive) constrained=\(path.isConstrained)
            """)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    public var isAvailable: Bool { state.withLock { $0.available } }
    /// Cellular, personal hotspot or Low Data Mode.
    public var isMobile: Bool { state.withLock { $0.mobile } }
    public var wifi: WiFiState { wifiState.withLock { $0 } }
}
