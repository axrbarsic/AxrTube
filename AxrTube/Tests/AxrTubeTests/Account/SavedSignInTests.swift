import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

/// Память вместо Keychain.
final class MemorySecrets: @unchecked Sendable {
    struct Refusal: Error {}

    private let lock = NSLock()
    private var values: [String: String] = [:]
    private var refusesToDelete = false

    var store: SecretStore {
        SecretStore(
            read: { [self] service, key in lock.withLock { values["\(service)/\(key)"] } },
            write: { [self] service, key, value in
                try lock.withLock {
                    if value == nil, refusesToDelete { throw Refusal() }
                    values["\(service)/\(key)"] = value
                }
            }
        )
    }

    var isEmpty: Bool { lock.withLock { values.isEmpty } }
    func refuseToDelete() { lock.withLock { refusesToDelete = true } }
}

@Suite("Сохранённый вход") struct SavedSignInTests {
    private let secrets = MemorySecrets()
    private var manager: TokenManager { TokenManager(keychainService: "test", store: secrets.store) }

    @Test func survivesRelaunch() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000), first = manager
        try await first.setToken(access: "a", refresh: "r", expiry: now, accountName: "Имя", avatarURL: URL(string: "https://e.x/a.jpg"))
        try await first.setSAPISID("s")
        let saved = manager.initialSnapshot
        #expect(saved.accessToken == "a" && saved.refreshToken == "r" && saved.tokenExpiry == now)
        #expect(saved.accountName == "Имя" && saved.accountAvatarURL?.lastPathComponent == "a.jpg" && saved.sapisid == "s")
        try await first.clearToken()
        #expect(secrets.isEmpty)
    }

    /// Эти имена записаны на телефоне: с другими вход пропадёт.
    @Test func namesOfRecordsAreFixed() throws {
        for (key, value) in ["access_token": "a", "refresh_token": "r", "sapisid": "s"] {
            try secrets.store.write("test", key, value)
        }
        let saved = manager.initialSnapshot
        #expect([saved.accessToken, saved.refreshToken, saved.sapisid] == ["a", "r", "s"])
    }

    @Test func lateAnswerDoesNotRestoreAccount() async throws {
        let manager = manager
        try await manager.setToken(access: "a", refresh: "r", expiry: nil, accountName: nil, avatarURL: nil, generation: 1)
        try await manager.clearToken(generation: 2)
        #expect(try await !manager.setToken(access: "late", refresh: nil, expiry: nil, accountName: nil, avatarURL: nil, generation: 1))
        #expect(try await !manager.setSAPISID("late", generation: 1))
        #expect(secrets.isEmpty)
    }

    @Test func credentialsInScript() throws {
        let html = #"<script id="base-js" src="/s/player/tv.js" nonce="x">"#
        #expect(ClientCredentialsSource.scriptAddress(in: html)?.absoluteString == "https://www.youtube.com/s/player/tv.js")
        let found = ClientCredentials(script: #"x={clientId:"12-ab.apps.googleusercontent.com",$f:"Secret_1"}"#)
        #expect(found == ClientCredentials(clientId: "12-ab.apps.googleusercontent.com", clientSecret: "Secret_1"))
        #expect(ClientCredentials(script: "clientId") == nil)
    }
}
