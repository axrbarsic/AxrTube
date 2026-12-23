import AxrTubeCore
import Foundation
import AxrTubeCore
import AxrYouTube

/// Ссылка на секунду ролика внутри приложения.
enum TimeLink {
    private static let scheme = AppLink.scheme

    static func url(_ seconds: TimeInterval) -> URL? { URL(string: "\(scheme)://seek/\(Int(seconds))") }

    static func seconds(in link: URL) -> TimeInterval? {
        guard link.scheme == scheme, link.host() == "seek" else { return nil }
        return TimeInterval(link.lastPathComponent)
    }

    /// Делает нажимаемыми адреса и метки времени вроде «1:23».
    static func text(_ plain: String) -> AttributedString {
        var text = AttributedString(plain)
        func link(_ range: Range<String.Index>?, to url: URL?) {
            guard let range, let place = Range(range, in: text), text[place].link == nil else { return }
            text[place].link = url
        }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for match in detector?.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) ?? [] {
            link(Range(match.range, in: plain), to: match.url)
        }
        for (range, seconds) in findTimestamps(in: plain) { link(range, to: url(seconds)) }
        return text
    }
}
