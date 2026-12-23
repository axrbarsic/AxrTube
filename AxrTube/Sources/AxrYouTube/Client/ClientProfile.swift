import Foundation

/// Под каким из приложений YouTube мы обращаемся к серверу. От этого зависит, какие
/// потоки он отдаст и какой вход примет.
package struct ClientProfile: Sendable {
    /// Сайт принимает cookie, а `googleapis.com` — ключ входа по коду с экрана.
    enum Host: String {
        case site = "https://www.youtube.com/youtubei/v1/"
        case api = "https://youtubei.googleapis.com/youtubei/v1/"
    }

    /// Чего клиент ждёт в запросе плеера; без нужного поля YouTube отвечает отказом.
    struct Needs: OptionSet {
        let rawValue: Int
        static let ageConsent = Needs(rawValue: 1), html5 = Needs(rawValue: 2), timestamp = Needs(rawValue: 4)
        static let visitor = Needs(rawValue: 8), embedPage = Needs(rawValue: 16)
        /// Первый ответ только выдаёт код посетителя, потоки приходят на повторный запрос.
        static let secondTry = Needs(rawValue: 32), attestation = Needs(rawValue: 64)
        static let browser: Needs = [.ageConsent, .html5, .timestamp, .visitor]
    }

    package let name: String
    /// Номер клиента для заголовка `X-YouTube-Client-Name`.
    package let id: String
    package let version: String
    var agent: String?
    var host = Host.site
    var needs: Needs = .ageConsent
    var query = ["key": publicKey]
    var sendsVisitorHeader = false
    var fields: [String: any Sendable] = english

    package var userAgent: String { agent ?? Self.chrome }

    /// Поле `context.client` запроса.
    func context(visitor: String? = nil, language: [String: any Sendable] = [:]) -> [String: Any] {
        var client = fields.merging(language) { $1 } as [String: Any]
        client["clientName"] = name
        client["clientVersion"] = version
        client["visitorData"] = visitor
        return ["client": client]
    }

    // MARK: Общее

    // Оба ключа открытые: первый лежит в коде страницы youtube.com, второй в yt-dlp.
    private static let publicKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8" // gitleaks:allow
    private static let deviceKey = "AIzaSyDCU8mBbAkSfXX4txZFpEpPEBoAOUMCxkU" // gitleaks:allow
    private static let deviceQuery = ["key": deviceKey, "prettyPrint": "false"]
    private static let english: [String: any Sendable] = ["hl": "en", "gl": "US"]
    private static let watching = english.merging(["clientScreen": "WATCH"]) { $1 }

    private static let chrome = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    /// «27_2» или «27_2_1». Берём настоящую версию: устаревшую YouTube отклоняет.
    package static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let parts = [version.majorVersion, version.minorVersion] + (version.patchVersion > 0 ? [version.patchVersion] : [])
        return parts.map(String.init).joined(separator: "_")
    }
}

// MARK: - Клиенты

package extension ClientProfile {
    /// Сайт: лента без входа, поиск, комментарии.
    static let web = ClientProfile(name: "WEB", id: "1", version: "2.20260206.01.00")

    /// Плеер сайта с аккаунтом: адреса дорожек приходят без проверки `rqh`.
    static let webAccount = ClientProfile(
        name: web.name, id: web.id, version: web.version, agent: chrome, needs: .browser, sendsVisitorHeader: true
    )

    /// Сайт в Safari: отдаёт HLS и для роликов с запретом встраивания.
    static let webSafari: ClientProfile = {
        let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)"
        return ClientProfile(
            name: "WEB", id: "1", version: "2.20260114.08.00", agent: agent,
            needs: ClientProfile.Needs.browser.subtracting(.ageConsent), sendsVisitorHeader: true,
            fields: ["hl": "en", "timeZone": "UTC", "utcOffsetMinutes": 0, "userAgent": agent]
        )
    }()

    /// Мобильный сайт на iPad: HLS без подтверждающего кода.
    static let mobileWeb = ClientProfile(
        name: "MWEB", id: "2", version: "2.20260115.01.00",
        agent: "Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)",
        needs: .browser, fields: watching
    )

    /// Плеер, встроенный в чужую страницу. Адрес такой страницы обязателен.
    static let embedded = ClientProfile(
        name: "WEB_EMBEDDED_PLAYER", id: "56", version: "1.20260115.01.00", agent: chrome,
        needs: [.ageConsent, .html5, .embedPage], fields: english.merging(["clientScreen": "EMBED"]) { $1 }
    )

    /// Творческая студия: дорожки без подтверждающего кода, но только с аккаунтом.
    static let studio = ClientProfile(
        name: "WEB_CREATOR", id: "62", version: "1.20240723.03.00",
        agent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
            + "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36,gzip(gfe)",
        needs: .browser, fields: watching
    )

    /// Телевизор. К нему привязан вход по коду, поэтому через него идёт всё личное.
    static let tv = ClientProfile(
        name: "TVHTML5", id: "7", version: "7.20260311.12.00", host: .api,
        needs: [.browser, .secondTry, .attestation]
    )

    /// iPhone: основной источник HLS.
    static let iOS: ClientProfile = {
        let version = "21.02.3", device = "iPhone16,2"
        return ClientProfile(
            name: "iOS", id: "5", version: version,
            agent: "com.google.ios.youtube/\(version) (\(device); U; CPU iOS \(systemVersion) like Mac OS X;)", host: .api,
            fields: watching.merging([
                "deviceMake": "Apple", "deviceModel": device, "osName": "iPhone",
                "osVersion": systemVersion.replacing("_", with: "."),
            ]) { $1 }
        )
    }()

    static let android: ClientProfile = {
        let version = "21.26.364"
        return ClientProfile(
            name: "ANDROID", id: "3", version: version,
            agent: "com.google.android.youtube/\(version) (Linux; U; Android 11) gzip", host: .api,
            fields: english.merging(["androidSdkVersion": 30, "osName": "Android", "osVersion": "11"]) { $1 }
        )
    }()

    /// Шлем Quest. Новее 1.65 брать нельзя: потоки придут в виде, непонятном AVPlayer.
    static let androidVR: ClientProfile = {
        let version = "1.65.10"
        let agent = "com.google.android.apps.youtube.vr.oculus/\(version) "
            + "(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
        return ClientProfile(
            name: "ANDROID_VR", id: "28", version: version, agent: agent, needs: .browser,
            query: deviceQuery, sendsVisitorHeader: true,
            fields: ["deviceMake": "Oculus", "deviceModel": "Quest 3", "androidSdkVersion": 32,
                     "userAgent": agent, "osName": "Android", "osVersion": "12L"]
        )
    }()

    /// Vision Pro: первый источник для режима «Только звук».
    static let visionOS: ClientProfile = {
        let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        return ClientProfile(
            name: "VISIONOS", id: "101", version: "1.02", agent: agent,
            needs: [.ageConsent, .html5, .visitor, .secondTry], query: deviceQuery, sendsVisitorHeader: true,
            fields: ["deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
                     "userAgent": agent, "osName": "visionOS", "osVersion": "26.5.23O471"]
        )
    }()
}
