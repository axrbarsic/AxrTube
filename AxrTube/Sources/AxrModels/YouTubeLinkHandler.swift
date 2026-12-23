import Foundation

/// Достаёт идентификатор ролика из ссылки YouTube любого вида.
public enum YouTubeLinkHandler {
    private static let sites: Set = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"]

    public static func videoID(from url: URL) -> String? {
        guard let link = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let query = link.queryItems?.first { $0.name == "v" }?.value
        let path = link.path.split(separator: "/").map(String.init)
        let host = link.host?.lowercased() ?? ""

        let candidate: String?
        switch link.scheme?.lowercased() {
        case "http", "https":
            if host == "youtu.be" {
                candidate = path.first
            } else if sites.contains(host) {
                switch path.first?.lowercased() {
                case "watch": candidate = query
                case "shorts", "v": candidate = path.dropFirst().first
                default: candidate = nil
                }
            } else {
                candidate = nil
            }
        case "youtube", "vnd.youtube":
            // youtube://ID, youtube://watch?v=ID и vnd.youtube:ID. Регистр в ID важен.
            candidate = query ?? (host.isEmpty ? path.first : link.host)
        default:
            candidate = nil
        }
        return candidate.flatMap { isVideoID($0) ? $0 : nil }
    }

    private static func isVideoID(_ text: String) -> Bool {
        text.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil
    }
}
