import Foundation

/// Убирает из журнала то, чему там не место: ключи, адреса с подписью, почту.
package enum JournalScrubber {
    package static let limit = 1500

    private static let rules: [(NSRegularExpression, String)] = [
        // Подпись потока лежит и в пути, и в параметрах, поэтому от адреса остаётся только сервер.
        (#"(https?://[^/\s"'?)]+)[^\s"')]*"#, "$1/…"),
        (#"[\w.+-]+@[\w-]+(\.[\w-]+)+"#, "<почта>"),
        (#"ya29\.[\w.-]+"#, "<ключ>"),
        (#"(?i)\b(bearer|oauth|sapisidhash|(?:access_|refresh_|id_)?token|api_?key|cookie|password|secret)\b(["'=:\s]+)[\w.\-/+%]{8,}"#, "$1$2<ключ>"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    package static func clean(_ text: String) -> String {
        var text = String(text.prefix(limit))
        for (rule, replacement) in rules {
            text = rule.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: replacement)
        }
        return text
    }
}
