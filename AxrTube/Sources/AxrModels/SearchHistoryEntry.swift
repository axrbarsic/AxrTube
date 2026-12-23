import Foundation

/// Запрос из истории поиска. Одинаковые запросы не повторяются.
public struct SearchHistoryEntry: Identifiable, Equatable, Codable, Sendable {
    public let query: String
    public let timestamp: Date
    public var id: String { query }

    public init(query: String, timestamp: Date = Date()) {
        (self.query, self.timestamp) = (query, timestamp)
    }
}
