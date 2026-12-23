import Foundation

/// Всё, что уже известно о ролике до его открытия.
public struct PreparedVideo: Sendable {
    /// Значение с пометкой: устаревшее показывают сразу и обновляют в фоне.
    public struct Saved<Value: Sendable>: Sendable {
        public let value: Value
        public let isStale: Bool
    }

    /// Адреса потока и отметок просмотра устаревшими не выдаются: они перестают работать.
    public var player: PlayerInfo?
    public var tracking: PlaybackTrackingURLs?
    public var next: Saved<NextInfo>?
    public var endCards: Saved<[EndCard]>?
    public var segments: Saved<[SponsorSegment]>?

    /// Какие части нашлись, для журнала.
    public var summary: String {
        let parts: [(String, Bool)] = [
            ("поток", player != nil), ("отметки", tracking != nil), ("далее", next != nil),
            ("заставки", endCards != nil), ("вставки", segments != nil),
        ]
        return parts.filter(\.1).map(\.0).joined(separator: ", ")
    }
}

/// Очередь подготовки: сначала то, что понадобится раньше.
public enum PrefetchPriority: Int, Comparable, Sendable {
    case neighbour, visible, nextInQueue

    public static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
}
