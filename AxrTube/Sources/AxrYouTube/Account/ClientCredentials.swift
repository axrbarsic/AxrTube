import Foundation
import os

private let log = Logger(subsystem: appSubsystem, category: "Credentials")

/// Пара «идентификатор + ключ» ТВ-версии YouTube. С ней работает вход по коду
/// с телевизора. Она общая для всех и открыто лежит в скрипте youtube.com/tv.
public struct ClientCredentials: Sendable, Equatable {
    public let clientId: String
    public let clientSecret: String

    /// На случай, если страница не открылась или изменилась.
    static let known = ClientCredentials(
        clientId: "861556708454-d6dlm3lh05idd8npek18k6be8ba3oc68.apps.googleusercontent.com",
        clientSecret: "SboVhoG9s0rNafixCSGGKXAT"
    )

    init(clientId: String, clientSecret: String) {
        (self.clientId, self.clientSecret) = (clientId, clientSecret)
    }

    init?(script: String) {
        let pair = /clientId:"([-\w]+\.apps\.googleusercontent\.com)",\s*[$\w]+:"(\w+)"/
        guard let match = script.firstMatch(of: pair) else { return nil }
        self.init(clientId: String(match.1), clientSecret: String(match.2))
    }
}

/// Берёт свежую пару со страницы ТВ-версии и помнит её до закрытия приложения.
public actor ClientCredentialsSource {
    private static let page = URL(string: "https://www.youtube.com/tv")!
    private static let television = "Mozilla/5.0 (SMART-TV; Linux; Tizen 5.0) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) SamsungBrowser/2.1 Chrome/56.0.2924.0 TV Safari/537.36"

    private let session: TrafficSession
    private var fresh: ClientCredentials?

    public init() {
        let setup = URLSessionConfiguration.default
        setup.timeoutIntervalForRequest = 15
        session = TrafficSession(configuration: setup)
    }

    public func credentials() async -> ClientCredentials {
        if fresh == nil {
            fresh = await read()
            log.notice("Ключи ТВ-входа: \(self.fresh == nil ? "запасные" : "со страницы", privacy: .public)")
        }
        return fresh ?? .known
    }

    private func read() async -> ClientCredentials? {
        guard let html = await text(at: Self.page), let address = Self.scriptAddress(in: html),
              let script = await text(at: address) else { return nil }
        return ClientCredentials(script: script)
    }

    static func scriptAddress(in html: String) -> URL? {
        html.firstMatch(of: /id="base-js" src="([^"]+)"/)
            .flatMap { URL(string: String($0.1), relativeTo: page)?.absoluteURL }
    }

    private func text(at url: URL) async -> String? {
        var request = URLRequest(url: url)
        if url == Self.page { request.setValue(Self.television, forHTTPHeaderField: "User-Agent") }
        guard let (data, response) = try? await session.data(for: request, .account),
              let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else {
            log.error("Не открылось: \(url.path, privacy: .public)")
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
