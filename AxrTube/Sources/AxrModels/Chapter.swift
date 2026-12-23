import Foundation

/// Глава ролика: тянется до начала следующей.
public struct Chapter: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let title: String
    public let startTime: TimeInterval

    public init(title: String, startTime: TimeInterval) {
        (id, self.title, self.startTime) = (UUID(), title, startTime)
    }
}
