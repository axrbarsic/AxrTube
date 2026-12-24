import Foundation

/// Одна строка журнала.
public struct JournalRecord: Codable, Equatable, Sendable, Identifiable {
    public enum Level: String, Codable, Sendable {
        case notice, error
        /// Пользователь сам отметил, что здесь что-то не так.
        case mark
    }

    public let at: Date
    public let level: Level
    public let area: String
    public let text: String
    /// Сколько раз это повторилось подряд.
    public var times: Int?

    public var id: String { "\(at.timeIntervalSince1970)-\(area)-\(text)" }

    package init(at: Date = Date(), level: Level, area: String, text: String, times: Int? = nil) {
        (self.at, self.level, self.area, self.text, self.times) = (at, level, area, text, times)
    }

    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    package func line() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var box = encoder.singleValueContainer()
            try box.encode(date.formatted(Self.style))
        }
        return (try? encoder.encode(self)).map { $0 + Data("\n".utf8) }
    }

    /// Недописанная при сбое строка пропускается, остальные читаются.
    package static func read(_ data: Data) -> [JournalRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try Date($0.singleValueContainer().decode(String.self), strategy: Self.style) }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(JournalRecord.self, from: $0) }
    }
}
