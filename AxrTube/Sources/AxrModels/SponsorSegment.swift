import Foundation

/// Отрезок ролика, отмеченный участниками SponsorBlock.
public struct SponsorSegment: Identifiable, Codable, Equatable, Sendable {
    /// Имена заданы сервисом SponsorBlock.
    public enum Category: String, Codable, CaseIterable, Sendable {
        case sponsor, interaction, intro, outro, preview, filler
        case selfPromo = "selfpromo"
        case musicOfftopic = "music_offtopic"
        case poiHighlight = "poi_highlight"
    }

    public let id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var category: Category

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, category: Category) {
        (self.id, self.start, self.end, self.category) = (id, start, end, category)
    }
}
