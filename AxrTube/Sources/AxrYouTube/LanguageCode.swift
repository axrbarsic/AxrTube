import Foundation

/// Приводит «ru-RU», «ru_RU» и «RU» к одному коду языка звуковой дорожки.
package enum LanguageCode {
    package static func normalized(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-").lowercased()
        let primary = value.split(separator: "-", maxSplits: 1).first.map(String.init) ?? value
        guard (2...3).contains(primary.count), primary.allSatisfy(\.isLetter), primary != "und" else { return nil }
        return primary
    }
}
