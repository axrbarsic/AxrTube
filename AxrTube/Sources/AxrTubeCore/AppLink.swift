import Foundation

/// Собственные ссылки приложения вида `axrtube://video/<id>`.
public enum AppLink {
    public static let scheme = "axrtube"

    public static func video(_ id: String) -> URL? { URL(string: "\(scheme)://video/\(id)") }

    public static func videoID(in url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme, url.host()?.lowercased() == "video",
              url.user() == nil, url.port == nil, url.pathComponents.count == 2,
              ShareIntentInbox.isValidVideoID(url.lastPathComponent) else { return nil }
        return url.lastPathComponent
    }
}
