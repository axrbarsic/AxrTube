import Foundation

/// Ищет на чужой веб-странице ссылку на ролик YouTube.
///
/// Сначала смотрит, чем страница называет саму себя (`og:url`, `canonical`),
/// затем обычные ссылки, описание JSON-LD и встроенный плеер.
enum PageLinkFinder {
    static func videoURL(in html: String) -> URL? {
        let tags = html.matches(of: /<(meta|link|a|iframe)\s[^>]*>/.ignoresCase()).map {
            (name: $0.1.lowercased(), attributes: attributes(String($0.0)))
        }
        func values(_ tag: String, _ attribute: String, where key: String? = nil, is expected: String = "") -> [String] {
            tags.filter { $0.name == tag && (key == nil || $0.attributes[key!]?.lowercased() == expected) }
                .compactMap { $0.attributes[attribute] }
        }
        // Поле может вести на саму статью, поэтому берём не первое, а первое подходящее.
        return values("meta", "content", where: "property", is: "og:url").lazy.compactMap(video).first
            ?? values("link", "href", where: "rel", is: "canonical").lazy.compactMap(video).first
            ?? values("a", "href").lazy.compactMap(video).first
            ?? structuredLinks(html).lazy.compactMap(video).first
            ?? values("iframe", "src").lazy.compactMap(embedded).first
    }

    private static func attributes(_ tag: String) -> [String: String] {
        let pairs = tag.matches(of: /([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/).map {
            ($0.1.lowercased(), String($0.2 ?? $0.3 ?? ""))
        }
        return Dictionary(pairs) { first, _ in first }
    }

    private static func structuredLinks(_ html: String) -> [String] {
        html.matches(of: /<script[^>]+application\/ld\+json[^>]*>(.*?)<\/script>/.ignoresCase().dotMatchesNewlines())
            .flatMap { $0.1.matches(of: /"url"\s*:\s*"([^"]+)"/) }
            .map { String($0.1).replacing("\\/", with: "/") }
    }

    private static func video(_ address: String) -> URL? {
        guard let url = web(address), let id = YouTubeLinkHandler.videoID(from: url),
              ShareIntentInbox.isValidVideoID(id) else { return nil }
        return url
    }

    private static func embedded(_ address: String) -> URL? {
        guard let url = web(address), let host = url.host()?.lowercased(),
              ["youtube.com", "youtube-nocookie.com"].contains(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host),
              url.pathComponents.count >= 3, url.pathComponents[1] == "embed",
              ShareIntentInbox.isValidVideoID(url.pathComponents[2]) else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(url.pathComponents[2])")
    }

    /// Адрес с именем пользователя или портом может выдавать себя за YouTube.
    private static func web(_ address: String) -> URL? {
        guard let url = URL(string: address.replacing("&amp;", with: "&")),
              ["http", "https"].contains(url.scheme?.lowercased()),
              url.user() == nil, url.password() == nil, url.port == nil else { return nil }
        return url
    }
}
