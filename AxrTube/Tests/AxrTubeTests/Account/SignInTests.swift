import Foundation
import os
import Testing
@testable import AxrYouTube
@testable import AxrTube
@testable import AxrTubeCore

/// Google в памяти: на каждый адрес отвечает заготовленной очередью, последний ответ повторяется.
private final class FakeGoogle: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (answers: [String: [(Int, String)]](), asked: [String]()))

    var api: GoogleAccountAPI {
        GoogleAccountAPI { [self] request in
            await Task.yield()
            let (path, form) = (request.url!.lastPathComponent, String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            let answer = state.withLock { state in
                state.asked.append("\(path)?\(form)")
                let queue = state.answers[path] ?? []
                if queue.count > 1 { state.answers[path]?.removeFirst() }
                return queue.first
            }
            guard let answer else { throw URLError(.badServerResponse) }
            return (Data(answer.1.utf8), answer.0)
        }
    }

    func answer(_ path: String, _ answers: (Int, String)...) { state.withLock { $0.answers[path] = answers } }
    func requests(to path: String) -> [String] { state.withLock { $0.asked.filter { $0.hasPrefix(path + "?") } } }
}

@Suite("Вход в аккаунт") @MainActor struct SignInTests {
    private let google = FakeGoogle(), secrets = MemorySecrets()
    private var storage: TokenManager { TokenManager(keychainService: "test", store: secrets.store) }

    init() {
        google.answer("code", (200, #"{"device_code":"d+1","user_code":"AB-12","verification_url":"https://g.co/d","expires_in":900,"interval":0}"#))
        google.answer("token", (200, #"{"access_token":"a1","refresh_token":"r1","expires_in":3600}"#))
        google.answer("accounts_list", (200, """
        {"contents":[{"accountItem":{"accountName":{"simpleText":"Чужой"}}},
        {"accountItem":{"isSelected":true,"accountName":{"runs":[{"text":"Алекс"}]},"accountPhoto":{"thumbnails":[{"url":"//e.x/a.jpg"}]}}}]}
        """))
        google.answer("tokeninfo", (200, #"{"sub":"42"}"#))
    }

    private func service() -> AuthService {
        AuthService(storage: storage, google: google.api, keys: { .known }, siteCookie: { token, id in .cookie("\(token)/\(id ?? "")") })
    }

    private func signedIn() async throws -> AuthService {
        let auth = service()
        auth.beginSignIn()
        try await until { auth.authSnapshot.sapisid != nil }
        return auth
    }

    private func until(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func waitsForApprovalAndRemembersAccount() async throws {
        google.answer("token", (428, #"{"error":"authorization_pending"}"#), (503, "занято"),
                      (200, #"{"access_token":"a1","refresh_token":"r1","expires_in":3600}"#))
        let auth = try await signedIn()
        #expect(auth.isSignedIn && auth.activation == nil && auth.completedSignIns == 1 && auth.error == nil)
        #expect(auth.accountName == "Алекс" && auth.accountAvatarURL?.absoluteString == "https://e.x/a.jpg" && auth.accountID == "42")
        #expect(auth.authSnapshot.phase == .signedIn && auth.authSnapshot.sapisid == "a1/42")
        #expect(google.requests(to: "token").first?.contains("code=d%2B1") == true)

        try await until { storage.initialSnapshot.sapisid == "a1/42" }
        let relaunched = service()
        #expect(relaunched.isSignedIn && relaunched.accountName == "Алекс" && relaunched.authSnapshot.accessToken == "a1")
    }

    @Test func expiredCodeIsReplaced() async throws {
        google.answer("token", (400, #"{"error":"expired_token"}"#), (428, #"{"error":"authorization_pending"}"#))
        let auth = service()
        auth.beginSignIn()
        try await until { google.requests(to: "code").count == 2 && auth.activation != nil }
        #expect(auth.activation?.page.absoluteString == "https://g.co/d?user_code=AB-12")
        #expect(auth.authSnapshot.phase == .signingIn)
        auth.cancelSignIn()
        #expect(auth.activation == nil && auth.authSnapshot.phase == .signedOut)
    }

    @Test func refusalIsShownAndCanBeRepeated() async throws {
        google.answer("token", (403, #"{"error":"access_denied"}"#), (200, #"{"access_token":"a1","expires_in":3600}"#))
        let auth = service()
        auth.beginSignIn()
        try await until { auth.error != nil }
        #expect(auth.authSnapshot.phase == .signedOut && auth.activation == nil)
        auth.beginSignIn()
        try await until { auth.isSignedIn }
        #expect(auth.error == nil)
    }

    /// «Отмена» на экране входа не выходит из аккаунта, который уже открыт.
    @Test func cancellingKeepsPreviousAccount() async throws {
        let auth = try await signedIn()
        google.answer("token", (428, #"{"error":"authorization_pending"}"#))
        auth.beginSignIn()
        try await until { auth.activation != nil }
        #expect(auth.authSnapshot.phase == .signedIn)
        auth.cancelSignIn()
        #expect(auth.isSignedIn && auth.authSnapshot.accessToken == "a1" && storage.initialSnapshot.refreshToken == "r1")
    }

    @Test func manyRequestsShareOneRenewal() async throws {
        try await storage.setToken(access: "old", refresh: "r1", expiry: .now - 10, accountName: "Алекс", avatarURL: nil)
        let auth = service()
        #expect(auth.isSignedIn && auth.authSnapshot.accessToken == nil)
        async let first = auth.validAccessToken()
        async let second = auth.validAccessToken()
        #expect(try await [first, second] == ["a1", "a1"])
        #expect(google.requests(to: "token").count == 1)
    }

    @Test func revokedAccessSignsOut() async throws {
        try await storage.setToken(access: nil, refresh: "r1", expiry: .now - 10, accountName: "Алекс", avatarURL: nil)
        google.answer("token", (400, #"{"error":"invalid_grant"}"#))
        let auth = service()
        await #expect(throws: (any Error).self) { try await auth.validAccessToken() }
        try await until { !auth.isSignedIn && secrets.isEmpty }
        #expect(auth.authSnapshot.phase == .signedOut)
    }

    @Test func lateRenewalDoesNotReturnAccount() async throws {
        try await storage.setToken(access: nil, refresh: "r1", expiry: .now - 10, accountName: "Алекс", avatarURL: nil)
        let auth = service()
        async let late = auth.validAccessToken()
        await Task.yield()
        #expect(await auth.signOut())
        _ = try? await late
        #expect(!auth.isSignedIn && auth.authSnapshot.accessToken == nil && secrets.isEmpty)
    }

    @Test func failedErasingIsNotCalledSignOut() async throws {
        let auth = try await signedIn()
        secrets.refuseToDelete()
        #expect(await !auth.signOut())
        #expect(auth.isSignedIn && auth.error != nil && auth.authSnapshot.phase == .secureStoreClearFailed)
        #expect(auth.authSnapshot.accessToken == nil)
    }

    /// Раньше отклонённый запрос повторялся при каждом запуске.
    @Test func refusedCookieIsNotAskedAgainUntilNewSignIn() async throws {
        let name = "axr-cookie-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let asked = OSAllocatedUnfairLock(initialState: 0)
        func launch() -> AuthService {
            AuthService(storage: storage, google: google.api, keys: { .known }, siteCookie: { _, _ in
                asked.withLock { $0 += 1 }
                return .refused
            }, defaults: defaults)
        }
        let first = launch()
        first.beginSignIn()
        try await until { asked.withLock { $0 } == 1 && first.accountID == "42" }
        try await until { storage.initialSnapshot.refreshToken == "r1" && defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("axr.account.cookie") } }
        let second = launch()
        try await until { second.accountID == "42" }
        try await Task.sleep(for: .milliseconds(50))
        #expect(second.isSignedIn && asked.withLock { $0 } == 1)
        second.beginSignIn()
        try await until { asked.withLock { $0 } == 2 }
    }

    @Test func onlyClearRefusalStopsAsking() {
        #expect(SiteCookie.answer(Data(#"{"status":"INVALID_TOKENS"}"#.utf8), status: 403) == .refused)
        for status in [0, 200, 429, 500] { #expect(SiteCookie.answer(Data(), status: status) == .unknown) }
    }

    @Test func readsBrowserAnswer() {
        let answer = #")]}'\#n{"status":"OK","cookies":[{"name":"SID","value":"1"},{"name":"SAPISID","value":"s"}]}"#
        #expect(SiteCookie.cookie(inBrowserAnswer: Data(answer.utf8)) == "s")
        #expect(SiteCookie.cookie(inBrowserAnswer: Data(#"{"status":"INVALID"}"#.utf8)) == nil)
    }
}
