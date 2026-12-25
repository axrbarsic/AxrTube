import AxrYouTube
import Foundation
import Observation
import AxrTubeCore

/// Вход в аккаунт Google: код с экрана, хранение, продление и выход.
///
/// `session` меняется при каждом входе и выходе. Ответ, начатый в прошлой сессии,
/// отбрасывается, поэтому не вернёт аккаунт, из которого уже вышли.
@MainActor
@Observable
public final class AuthService {
    /// Код, который подтверждают на странице Google.
    public struct Activation: Sendable, Equatable {
        public let userCode: String
        public let page: URL
        public let expiresAt: Date
    }

    public private(set) var isSignedIn = false
    public private(set) var authSnapshot = AuthSessionSnapshot.signedOut(generation: 0)
    public private(set) var accountName: String?
    public private(set) var accountAvatarURL: URL?
    /// Постоянный номер аккаунта. Известен через секунду-другую после запуска.
    public private(set) var accountID: String?
    /// Растёт с каждым удачным входом.
    public private(set) var completedSignIns = 0
    public internal(set) var activation: Activation?
    public var error: (any Error)?

    @ObservationIgnored let google: GoogleAccountAPI
    @ObservationIgnored let keys: @Sendable () async -> ClientCredentials
    @ObservationIgnored private let siteCookie: @Sendable (_ accessToken: String, _ accountID: String?) async -> SiteCookie.Answer
    /// Когда Google отказал в куке сайта.
    @ObservationIgnored private let cookieRefusal: SavedValue<Date>
    @ObservationIgnored private let storage: TokenManager

    @ObservationIgnored private var accessToken: String?
    @ObservationIgnored private var refreshToken: String?
    @ObservationIgnored private var expiry: Date?
    @ObservationIgnored private var cookie: String?
    @ObservationIgnored private var session: UInt64 = 0

    @ObservationIgnored var signingIn: Task<Void, Never>?
    @ObservationIgnored var pauseBeforeAsking: Task<Void, Never>?
    @ObservationIgnored private var renewal: Task<String, any Error>?
    @ObservationIgnored private var renewalTimer: Task<Void, Never>?
    @ObservationIgnored private var details: Task<Void, Never>?

    public convenience init() {
        let source = ClientCredentialsSource()
        self.init(storage: TokenManager(), google: GoogleAccountAPI(), keys: { await source.credentials() },
                  siteCookie: SiteCookie.fetch)
    }

    init(storage: TokenManager, google: GoogleAccountAPI, keys: @escaping @Sendable () async -> ClientCredentials,
         siteCookie: @escaping @Sendable (String, String?) async -> SiteCookie.Answer, defaults: UserDefaults = .standard) {
        cookieRefusal = SavedValue("axr.account.cookieRefusedAt.v1", in: defaults)
        (self.storage, self.google, self.keys, self.siteCookie) = (storage, google, keys, siteCookie)
        let saved = storage.initialSnapshot
        (refreshToken, expiry, cookie) = (saved.refreshToken, saved.tokenExpiry, saved.sapisid)
        (accountName, accountAvatarURL) = (saved.accountName, saved.accountAvatarURL)
        // Просроченный токен не отдаём: с ним запросы только получат отказ.
        if expiry.map({ $0 > .now }) ?? true { accessToken = saved.accessToken }
        isSignedIn = accessToken != nil || refreshToken != nil
        guard isSignedIn else { return }
        publish()
        planRenewal(after: 0)
        loadDetails()
    }

    // MARK: - Токен

    /// Действующий токен. Одновременные просьбы ждут одного и того же продления.
    public func validAccessToken() async throws -> String {
        if let accessToken, let expiry, expiry > .now { return accessToken }
        return try await renew()
    }

    /// Приложение снова на экране: проверить код, если его ждут, и продлить вход заранее.
    public func handleForeground() {
        pauseBeforeAsking?.cancel()
        Task { await renewIfNeeded() }
    }

    private func renewIfNeeded() async {
        guard refreshToken != nil, accessToken == nil || (expiry?.timeIntervalSinceNow ?? .infinity) < 300 else { return }
        do { _ = try await renew() } catch { authLog.error("Вход не продлён: \(String(describing: error))") }
    }

    private func renew() async throws -> String {
        try Task.checkCancellation()
        guard let refreshToken else { throw AuthError.notSignedIn }
        let work = renewal ?? Task { [session, google, keys] in
            let tokens: GoogleAccountAPI.Tokens
            do {
                let keys = await keys()
                tokens = try await retrying("продление входа", attempts: 2) { try await google.renew(refreshToken, keys) }
            } catch AuthError.revoked where self.session == session {
                renewal = nil // иначе выход отменит сам себя
                await signOut()
                throw AuthError.revoked
            }
            guard session == self.session else { throw CancellationError() }
            await use(tokens)
            return tokens.accessToken
        }
        renewal = work
        defer { if renewal == work { renewal = nil } }
        let token = try await work.value
        try Task.checkCancellation()
        return token
    }

    private func planRenewal(after shortest: TimeInterval) {
        renewalTimer?.cancel()
        guard let expiry, refreshToken != nil else { return }
        let pause = max(expiry.timeIntervalSinceNow - 300, shortest)
        renewalTimer = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
            await self?.renewIfNeeded()
        }
    }

    private func use(_ tokens: GoogleAccountAPI.Tokens) async {
        accessToken = tokens.accessToken
        refreshToken = tokens.refreshToken ?? refreshToken
        // Минута запаса на дорогу запроса.
        expiry = tokens.expiresIn.map { .now + $0 - 60 }
        isSignedIn = true
        publish()
        planRenewal(after: 60)
        await save()
    }

    // MARK: - Вход и выход

    func finishSignIn(with tokens: GoogleAccountAPI.Tokens) async {
        startSession()
        // Подробности прошлого аккаунта к новому не относятся.
        forgetAccount()
        cookieRefusal.defaults.removeObject(forKey: cookieRefusal.key)
        completedSignIns += 1
        await use(tokens)
        loadDetails()
    }

    /// `false`, если сохранённый вход стереть не удалось: тогда выход можно повторить.
    @discardableResult
    public func signOut() async -> Bool {
        cancelSignIn()
        startSession()
        forgetAccount()
        isSignedIn = false
        publish(.signingOut)
        let session = session
        do {
            try await storage.clearToken(generation: session)
            guard session == self.session else { return false }
            publish()
            return true
        } catch {
            guard session == self.session else { return false }
            authLog.error("Сохранённый вход не стёрт")
            isSignedIn = true
            self.error = AuthError.stillSaved
            publish(.secureStoreClearFailed)
            return false
        }
    }

    private func startSession() {
        session += 1
        renewal?.cancel()
        renewalTimer?.cancel()
        details?.cancel()
        (renewal, renewalTimer, details) = (nil, nil, nil)
    }

    private func forgetAccount() {
        (accessToken, refreshToken, expiry, cookie) = (nil, nil, nil, nil)
        (accountName, accountAvatarURL, accountID) = (nil, nil, nil)
        FeedShelf.shared.forgetEverything()
    }

    /// Имя, номер аккаунта и кука сайта. Вход считается удачным и без них.
    private func loadDetails() {
        details = Task { [session, google, siteCookie] in
            guard let token = try? await validAccessToken(), session == self.session else { return }
            if accountName == nil,
               let profile = try? await retrying("профиль", { try await google.profile(token) }), session == self.session {
                (accountName, accountAvatarURL) = (profile.name, profile.picture)
                await save()
            }
            let id = await google.accountID(token)
            guard session == self.session else { return }
            accountID = id
            guard cookie == nil, cookieRefusal.load().map({ -$0.timeIntervalSinceNow > SiteCookie.pause }) ?? true else { return }
            let answer = await siteCookie(token, id)
            guard session == self.session else { return }
            if answer == .refused { cookieRefusal.save(.now) }
            guard case .cookie(let fresh) = answer else { return }
            cookie = fresh
            publish()
            await save()
        }
    }

    // MARK: - Хранение и оповещение

    private func save() async {
        do {
            try await storage.setToken(access: accessToken, refresh: refreshToken, expiry: expiry,
                                       accountName: accountName, avatarURL: accountAvatarURL, generation: session)
            try await storage.setSAPISID(cookie, generation: session)
        } catch {
            // До закрытия приложения вход работает и так.
            authLog.error("Вход не сохранён: \(String(describing: error))")
        }
    }

    func publish(_ phase: AuthSessionSnapshot.Phase? = nil) {
        let usual: AuthSessionSnapshot.Phase = isSignedIn ? .signedIn : signingIn != nil ? .signingIn : .signedOut
        authSnapshot = AuthSessionSnapshot(generation: authSnapshot.generation + 1, phase: phase ?? usual,
                                           accessToken: accessToken, sapisid: cookie)
    }
}

let authLog = AppLog(category: "Auth")
