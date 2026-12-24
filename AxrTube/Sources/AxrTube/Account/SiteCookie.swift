import AxrYouTube
import Foundation
import AxrTubeCore

/// Меняет ТВ-вход на куку сайта SAPISID: некоторые запросы youtube.com понимают только её.
/// Google отдаёт её не всем, поэтому без неё приложение тоже работает.
enum SiteCookie {
    enum Answer: Equatable, Sendable {
        case cookie(String)
        /// Google ответил «нет». Повторять то же самое в ближайшее время бесполезно.
        case refused
        /// Помешала сеть, или ответ непонятен: можно спросить при следующем запуске.
        case unknown
    }

    /// Столько не спрашиваем после отказа.
    static let pause: TimeInterval = 30 * 86_400

    static func fetch(accessToken: String, accountID: String?) async -> Answer {
        // У временной сессии своё хранилище: чужие куки в приложение не попадут.
        let session = TrafficSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        var direct = URLRequest(url: URL(string: "https://accounts.google.com/accounts/OAuthLogin?source=youtube&issueuberauth=1")!)
        direct.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        // Переадресации доводят до youtube.com и по дороге ставят куки.
        _ = try? await session.data(for: direct, .account)
        let site = URL(string: "https://www.youtube.com")!
        if let cookie = session.configuration.httpCookieStorage?.cookies(for: site)?.first(where: { $0.name == "SAPISID" }) {
            return .cookie(cookie.value)
        }

        guard let accountID else { return .unknown }
        var browser = GoogleAccountAPI.form("https://accounts.google.com/oauth/multilogin?source=ChromiumBrowser&reuseCookies=0", [:])
        browser.setValue("MultiBearer \(accessToken):\(accountID)", forHTTPHeaderField: "Authorization")
        browser.httpBody = Data(" ".utf8)
        guard let (body, response) = try? await session.data(for: browser, .account) else { return .unknown }
        return answer(body, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func answer(_ body: Data, status: Int) -> Answer {
        if let value = cookie(inBrowserAnswer: body) { return .cookie(value) }
        return [400, 401, 403].contains(status) ? .refused : .unknown
    }

    /// Перед JSON стоит `)]}'`, чтобы ответ нельзя было выполнить как скрипт.
    static func cookie(inBrowserAnswer body: Data) -> String? {
        guard let start = body.firstIndex(of: UInt8(ascii: "{")) else { return nil }
        // Первая скобка может быть и частью защитной приставки, но в ней только закрывающая.
        let answer = JSON(try? JSONSerialization.jsonObject(with: body[start...]))
        guard answer["status"].string == "OK" else { return nil }
        return answer["cookies"].list.first { $0["name"].string == "SAPISID" }?["value"].string
    }
}
