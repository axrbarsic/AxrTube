import Foundation

public enum TranscriptSource: String, Codable, Equatable, Sendable {
    case youtubeCaptions
    case appleTranslation

    public var displayName: String {
        switch self {
        case .youtubeCaptions: "Русские субтитры YouTube"
        case .appleTranslation: "Перевод Apple на устройстве"
        }
    }
}

public enum TranscriptExportPolicy {
    public static func timestamp(_ time: TimeInterval) -> String {
        let total = max(0, Int(time.rounded(.down)))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public static func safeFilename(_ value: String) -> String {
        let disallowed = CharacterSet.alphanumerics
            .union(.whitespaces)
            .union(CharacterSet(charactersIn: "-_.()"))
            .inverted
        let cleaned = value
            .components(separatedBy: disallowed)
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(cleaned.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        return limited.isEmpty ? "Стенограмма" : limited
    }
}

private extension String {
}
