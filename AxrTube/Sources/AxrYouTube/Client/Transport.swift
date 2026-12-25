import CryptoKit
import Foundation

/// Чем подписан запрос.
enum Signature {
    case none
    /// Ключ входа. Открытый ключ приложения вместе с ним не отправляется.
    case account(String?)
    /// Вход на сайте: по cookie, а без неё по ключу входа.
    case site
    /// То же, но строго этим ключом.
    case siteToken(String)
}

/// Один запрос к YouTube.
struct Call {
    var endpoint: String
    var client = ClientProfile.web
    var signature = Signature.none
    var purpose = TrafficPurpose.catalog
    var host: ClientProfile.Host?
    /// Кем представиться в теле запроса; по умолчанию — самим клиентом.
    var context: [String: Any]?
    var body: [String: Any] = [:]
    var timeout: TimeInterval?
    /// Какие поля ответа прислать; без этого YouTube присылает всё.
    var fields: String?
}

extension InnerTubeAPI {
    static let site = "https://www.youtube.com"

    @discardableResult
    func send(_ call: Call) async throws -> JSON {
        let client = call.client, host = call.host ?? client.host
        var query = client.query
        var headers = [
            "Content-Type": "application/json",
            "X-YouTube-Client-Name": client.id, "X-YouTube-Client-Version": client.version,
        ]
        headers["User-Agent"] = client.agent
        if host == .site { headers["Origin"] = Self.site }
        if client.sendsVisitorHeader { headers["X-Goog-Visitor-Id"] = visitorData }

        switch call.signature {
        case .none, .account(nil): break
        case .account(let token?): (headers["Authorization"], query) = ("Bearer " + token, [:])
        case .site:
            if let sapisid {
                (headers["Authorization"], headers["X-Origin"]) = (Self.cookieSignature(sapisid), "1")
            } else if let authToken {
                (headers["Authorization"], headers["X-Goog-AuthUser"]) = ("Bearer " + authToken, "0")
            }
        case .siteToken(let token): (headers["Authorization"], headers["X-Goog-AuthUser"]) = ("Bearer " + token, "0")
        }

        if let fields = call.fields { query["$fields"] = fields }
        guard var link = URLComponents(string: host.rawValue + call.endpoint) else { throw APIError.invalidURL(call.endpoint) }
        if !query.isEmpty { link.queryItems = query.sorted { $0.key < $1.key }.map(URLQueryItem.init) }
        guard let url = link.url else { throw APIError.invalidURL(call.endpoint) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = headers
        if let timeout = call.timeout { request.timeoutInterval = timeout }
        var body = call.body
        body["context"] = call.context ?? client.context()
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let began = Date()
        let (data, response) = try await session.data(for: request, call.purpose)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let problem = JSON(answer)["error", "message"].string ?? ""
        tubeLog.notice("/\(call.endpoint) \(client.name) \(status) \(Int(-began.timeIntervalSinceNow * 1000)) мс, \(data.count >> 10) КБ \(problem)")
        guard 200..<300 ~= status else { throw APIError.httpError(status) }
        guard let answer else { throw APIError.decodingError("Root JSON is not a dictionary") }
        return JSON(answer)
    }

    /// Подпись, которой сайт YouTube подтверждает вход по cookie.
    static func cookieSignature(_ cookie: String, at date: Date = .now) -> String {
        let time = Int(date.timeIntervalSince1970)
        let hash = Insecure.SHA1.hash(data: Data("\(time) \(cookie) \(site)".utf8))
        return "SAPISIDHASH \(time)_" + hash.map { String(format: "%02x", $0) }.joined()
    }

    /// Обычная страница сайта.
    func page(_ url: URL, for purpose: TrafficPurpose, agent: String? = nil) async throws -> String? {
        var request = URLRequest(url: url)
        if let agent {
            request.timeoutInterval = Self.patience
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            request.setValue("text/html", forHTTPHeaderField: "Accept")
        }
        let (data, response) = try await session.data(for: request, purpose)
        guard let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
