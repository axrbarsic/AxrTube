import Foundation
import Network
import os

let tubeLog = Logger(subsystem: appSubsystem, category: "InnerTube")

/// Обращения к YouTube от имени одного зрителя. Здесь хранится только состояние:
/// кто вошёл и какой код посетителя выдал сервер. Отправка — в `Transport.swift`,
/// запросы — в папке `Requests`, разбор ответов — в папке `Reading`.
public actor InnerTubeAPI {
    /// Слишком долгое ожидание хуже ошибки: после неё можно попробовать другой источник.
    static let patience: TimeInterval = 30

    package let session: TrafficSession
    package internal(set) var authToken: String?
    /// Cookie сайта. С ней сайт узнаёт аккаунт там, где ключ входа не принимает.
    package internal(set) var sapisid: String?
    /// Под этим кодом YouTube запоминает рекомендации для устройства.
    package var visitorData: String?
    /// Номер версии плеера сайта и время, когда мы его узнали.
    var playerTimestamp: (value: Int, date: Date)?

    private var authGeneration: UInt64?
    private var network: Set<String>?
    private nonisolated let monitor = NWPathMonitor()

    public init(authToken: String? = nil) {
        let settings = URLSessionConfiguration.default
        settings.timeoutIntervalForRequest = Self.patience
        settings.timeoutIntervalForResource = 2 * Self.patience
        settings.waitsForConnectivity = true
        self.init(authToken: authToken, session: TrafficSession(configuration: settings))
        monitor.pathUpdateHandler = { [weak self] path in
            let interfaces = path.status == .satisfied ? Set(path.availableInterfaces.map(\.name)) : nil
            Task { await self?.networkChanged(to: interfaces) }
        }
        monitor.start(queue: .global(qos: .background))
    }

    package init(authToken: String?, session: TrafficSession) {
        self.session = session
        self.authToken = authToken
    }

    /// Код посетителя привязан к адресу сети. После включения VPN или перехода с Wi-Fi
    /// на сотовую старый код приводит к отказам, поэтому его забываем.
    private func networkChanged(to interfaces: Set<String>?) {
        if let network, let interfaces, network != interfaces { visitorData = nil }
        network = interfaces
    }

    // MARK: Вход

    /// После первого `applyAuthSnapshot` отдельные значения не принимаются: они могли
    /// быть прочитаны до выхода из аккаунта.
    public func setAuthToken(_ token: String?) {
        if authGeneration == nil { authToken = token }
    }

    public func setSAPISID(_ value: String?) {
        if authGeneration == nil { sapisid = value }
    }

    /// Ставит состояние входа целиком. Опоздавшие старые состояния отбрасываются.
    public func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async {
        if let authGeneration, snapshot.generation <= authGeneration { return }
        authGeneration = snapshot.generation
        (authToken, sapisid) = (snapshot.accessToken, snapshot.sapisid)
        tubeLog.notice("auth generation=\(snapshot.generation, privacy: .public) phase=\(snapshot.phase.rawValue, privacy: .public)")
    }

    /// Ключ именно того входа, при котором пользователь начал действие.
    func bearer(generation: UInt64) throws -> String {
        try Task.checkCancellation()
        guard authGeneration == generation, let authToken else { throw APIError.notAuthenticated }
        return authToken
    }

    var authSnapshot: AuthSessionSnapshot {
        AuthSessionSnapshot(
            generation: authGeneration ?? 0, phase: authToken == nil && sapisid == nil ? .signedOut : .signedIn,
            accessToken: authToken, sapisid: sapisid
        )
    }
}
