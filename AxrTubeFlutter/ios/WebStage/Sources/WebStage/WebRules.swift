import Foundation

/// Что браузер открывает сам, что отдаёт плееру и какими словами говорит о неудаче.
enum WebRules {
    static let most = 16 << 20

    static func isMagnet(_ url: URL) -> Bool { url.scheme?.lowercased() == "magnet" }

    /// Чужие приложения сайт не открывает.
    static func isPage(_ url: URL) -> Bool {
        ["http", "https", "about", "data", "blob", "javascript"].contains(url.scheme?.lowercased() ?? "")
    }

    /// Страница того же сайта.
    static func isSameSite(_ url: URL, _ page: URL?) -> Bool {
        func site(_ url: URL?) -> ArraySlice<Substring>? { url?.host()?.split(separator: ".").suffix(2) }
        return site(url) != nil && site(url) == site(page)
    }

    /// Часть сайтов не говорит, что это за файл: тогда берём его и смотрим внутрь.
    static func mayBeTorrent(url: URL?, name: String?, type: String?) -> Bool {
        let names = "\(url?.absoluteString ?? "") \(name ?? "")".lowercased(), kind = (type ?? "").lowercased()
        if kind.contains("bittorrent") || names.contains(".torrent") { return true }
        let isVague = kind.isEmpty || ["octet-stream", "force-download", "x-download", "application/download"].contains(where: kind.contains)
        return isVague && ![".apk", ".zip", ".rar", ".exe", ".mkv", ".mp4", ".avi", ".dmg", ".pdf"].contains(where: names.contains)
    }

    /// Внутри .torrent всегда словарь с описанием раздачи. `nil` — всё в порядке.
    static func flaw(in file: Data) -> String? {
        if file.count <= most, file.first == UInt8(ascii: "d"), file.range(of: Data("4:info".utf8)) != nil { return nil }
        let start = String(decoding: file.prefix(64), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return start.hasPrefix("<") ? "Вместо файла сайт прислал страницу: возможно, нужно войти" : "Это не файл .torrent"
    }

    /// `nil` — это не беда: переход отменили или страница оказалась файлом.
    static func trouble(_ error: any Error) -> String? {
        let reason = error as NSError
        if reason.domain == "WebKitErrorDomain", [102, 204].contains(reason.code) { return nil }
        switch (reason.domain, reason.code) {
        case (NSURLErrorDomain, NSURLErrorCancelled): return nil
        case (NSURLErrorDomain, NSURLErrorNotConnectedToInternet), (NSURLErrorDomain, NSURLErrorDataNotAllowed): return "Нет интернета"
        case (NSURLErrorDomain, NSURLErrorCannotFindHost), (NSURLErrorDomain, NSURLErrorDNSLookupFailed):
            return "Такого сайта нет, или пропал интернет"
        case (NSURLErrorDomain, NSURLErrorCannotConnectToHost), (NSURLErrorDomain, NSURLErrorNetworkConnectionLost):
            return "Сайт не отвечает. Его могли закрыть здесь"
        case (NSURLErrorDomain, NSURLErrorTimedOut): return "Сайт слишком долго молчит"
        case (NSURLErrorDomain, NSURLErrorSecureConnectionFailed): return "Защищённое соединение с сайтом не получилось"
        case (NSURLErrorDomain, NSURLErrorServerCertificateUntrusted), (NSURLErrorDomain, NSURLErrorServerCertificateHasBadDate),
             (NSURLErrorDomain, NSURLErrorServerCertificateHasUnknownRoot), (NSURLErrorDomain, NSURLErrorServerCertificateNotYetValid):
            return "У сайта неверный сертификат, входить туда опасно"
        default: return "Страница не открылась: \(reason.localizedDescription)"
        }
    }
}
