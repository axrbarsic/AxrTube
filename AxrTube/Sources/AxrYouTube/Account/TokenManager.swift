import Foundation

/// Сохранённый вход в аккаунт.
///
/// Каждый вход и выход получает растущий номер поколения. Запись с номером меньше
/// последнего отбрасывается: запоздавший ответ прошлого входа не вернёт аккаунт,
/// из которого уже вышли.
public actor TokenManager {
    public struct Snapshot: Sendable {
        public internal(set) var accessToken: String?
        public internal(set) var refreshToken: String?
        public internal(set) var tokenExpiry: Date?
        public internal(set) var accountName: String?
        public internal(set) var accountAvatarURL: URL?
        /// Кука сайта: ею подписываются запросы, которых нет у ТВ-входа.
        public internal(set) var sapisid: String?
    }

    /// Имена записей менять нельзя: пропадёт вход у уже установленного приложения.
    private enum Entry: String, CaseIterable {
        case access = "access_token"
        case refresh = "refresh_token"
        case expiry = "token_expiry"
        case name = "account_name"
        case avatar = "avatar_url"
        case cookie = "sapisid"
    }

    /// То, что было сохранено к запуску приложения.
    public nonisolated let initialSnapshot: Snapshot

    public static let service = "com.axrtube.auth"

    private let store: SecretStore
    private let service: String
    private var newest: UInt64 = 0

    public init(keychainService: String = service) {
        self.init(keychainService: keychainService, store: .keychain)
    }

    package init(keychainService service: String, store: SecretStore) {
        func saved(_ entry: Entry) -> String? { store.read(service, entry.rawValue) }
        (self.service, self.store) = (service, store)
        initialSnapshot = Snapshot(
            accessToken: saved(.access), refreshToken: saved(.refresh),
            tokenExpiry: saved(.expiry).flatMap { try? Date($0, strategy: .iso8601) },
            accountName: saved(.name), accountAvatarURL: saved(.avatar).flatMap(URL.init(string:)),
            sapisid: saved(.cookie)
        )
    }

    /// `false`, если запись запоздала и ничего не сохранено.
    @discardableResult
    public func setToken(
        access: String?, refresh: String?, expiry: Date?, accountName: String?, avatarURL: URL?,
        generation: UInt64 = 0
    ) throws -> Bool {
        guard accept(generation) else { return false }
        try save(access, as: .access)
        try save(refresh, as: .refresh)
        try save(expiry?.formatted(.iso8601), as: .expiry)
        try save(accountName, as: .name)
        try save(avatarURL?.absoluteString, as: .avatar)
        return true
    }

    @discardableResult
    public func setSAPISID(_ value: String?, generation: UInt64 = 0) throws -> Bool {
        guard accept(generation) else { return false }
        try save(value, as: .cookie)
        return true
    }

    /// Выход из аккаунта. Сбой на одной записи не мешает стереть остальные.
    public func clearToken(generation: UInt64? = nil) throws {
        guard accept(generation ?? newest + 1) else { return }
        var failure: (any Error)?
        for entry in Entry.allCases {
            do { try save(nil, as: entry) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }

    /// Отбросить всё, что начато до этого поколения, ничего не стирая.
    public func invalidate(generation: UInt64) {
        _ = accept(generation)
    }

    private func accept(_ generation: UInt64) -> Bool {
        guard generation >= newest else { return false }
        newest = generation
        return true
    }

    private func save(_ value: String?, as entry: Entry) throws {
        try store.write(service, entry.rawValue, value)
    }
}
