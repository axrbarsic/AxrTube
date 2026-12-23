import AxrYouTube
import Foundation
import AxrTubeCore

/// Запросы к Google, из которых состоит вход «как на телевизоре» (RFC 8628).
struct GoogleAccountAPI: Sendable {
    struct DeviceCode: Decodable, Sendable {
        let deviceCode, userCode, verificationUrl: String
        let expiresIn: TimeInterval
        let interval: TimeInterval?
    }

    struct Tokens: Decodable, Sendable {
        let accessToken: String
        let refreshToken: String?
        let expiresIn: TimeInterval?
    }

    private struct Refusal: Decodable { let error: String }

    var send: @Sendable (URLRequest) async throws -> (body: Data, status: Int) = { request in
        let (body, response) = try await TrafficSession.shared.data(for: request, .account)
        return (body, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: - Вход и продление

    func requestCode(_ keys: ClientCredentials) async throws -> DeviceCode {
        // `openid` нужен, чтобы узнавать номер аккаунта.
        try await answer(to: "https://oauth2.googleapis.com/device/code", keys, [
            "scope": "openid http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content "
                + "https://www.googleapis.com/auth/youtube",
        ])
    }

    func tokens(for code: DeviceCode, _ keys: ClientCredentials) async throws -> Tokens {
        try await answer(to: "https://oauth2.googleapis.com/token", keys, [
            "code": code.deviceCode, "grant_type": "http://oauth.net/grant_type/device/1.0",
        ])
    }

    func renew(_ refreshToken: String, _ keys: ClientCredentials) async throws -> Tokens {
        try await answer(to: "https://oauth2.googleapis.com/token", keys, [
            "refresh_token": refreshToken, "grant_type": "refresh_token",
        ])
    }

    private func answer<Answer: Decodable>(
        to address: String, _ keys: ClientCredentials, _ fields: [String: String]
    ) async throws -> Answer {
        let keyFields = ["client_id": keys.clientId, "client_secret": keys.clientSecret]
        let (body, status) = try await send(Self.form(address, fields.merging(keyFields) { $1 }))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        if let refusal = try? decoder.decode(Refusal.self, from: body) {
            switch refusal.error {
            case "authorization_pending": throw AuthError.waitingForApproval
            case "slow_down": throw AuthError.askingTooOften
            case "expired_token": throw AuthError.codeExpired
            case "access_denied": throw AuthError.declined
            case "invalid_grant", "invalid_client", "unauthorized_client": throw AuthError.revoked
            default: break
            }
        }
        guard 200..<300 ~= status else { throw APIError.httpError(status) }
        guard let answer = try? decoder.decode(Answer.self, from: body) else { throw AuthError.badAnswer }
        return answer
    }

    static func form(_ address: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // Плюс и амперсанд внутри значения изменили бы смысл запроса.
        let safe = CharacterSet(charactersIn: "-._~").union(.alphanumerics)
        request.httpBody = Data(fields.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: safe) ?? "")"
        }.joined(separator: "&").utf8)
        return request
    }

    // MARK: - Кто вошёл

    /// Имя и картинка аккаунта, выбранного на ТВ-версии YouTube.
    func profile(_ accessToken: String) async throws -> (name: String?, picture: URL?) {
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/account/accounts_list")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let client = ["clientName": ClientProfile.tv.name, "clientVersion": ClientProfile.tv.version, "hl": "en", "gl": "US"]
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "context": ["client": client],
            "accountReadMask": ["returnOwner": true, "returnBrandAccounts": true, "returnPersonaAccounts": false],
        ])
        let (body, status) = try await send(request)
        guard 200..<300 ~= status else { throw APIError.httpError(status) }
        var accounts: [JSON] = []
        JSON(try JSONSerialization.jsonObject(with: body)).walk { name, value in
            if name == "accountItem" { accounts.append(value) }
            return name == "accountItem"
        }
        guard let account = accounts.first(where: { $0["isSelected"].bool == true }) ?? accounts.first else {
            throw AuthError.badAnswer
        }
        return (account["accountName"].text, account["accountPhoto"].picture)
    }

    /// Постоянный номер аккаунта Google. Токен идёт в теле: адреса запросов попадают в журналы.
    func accountID(_ accessToken: String) async -> String? {
        let request = Self.form("https://www.googleapis.com/oauth2/v3/tokeninfo", ["access_token": accessToken])
        guard let (body, _) = try? await send(request) else { return nil }
        return JSON(try? JSONSerialization.jsonObject(with: body))["sub"].string
    }
}
