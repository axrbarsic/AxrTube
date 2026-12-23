import Foundation

/// Части ролика, которые плеер перескочит сам: качать их незачем.
public struct SkippedParts: Equatable, Sendable {
    public static let none = SkippedParts([])

    /// Плеер замечает вставку не мгновенно, поэтому её начало нужно иметь под рукой.
    static let lead = 1.0
    /// Перемотка попадает в конец вставки с небольшой погрешностью.
    static let tail = 0.5

    /// По порядку, пересекающиеся склеены.
    public let ranges: [ClosedRange<Double>]

    public init(_ parts: [ClosedRange<Double>]) {
        ranges = parts.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { merged, part in
            guard let last = merged.last, part.lowerBound <= last.upperBound else { return merged.append(part) }
            merged[merged.count - 1] = last.lowerBound...max(last.upperBound, part.upperBound)
        }
    }

    public var isEmpty: Bool { ranges.isEmpty }

    /// Сегменты, целиком лежащие внутри вставок.
    func indices(starts: [Double], durations: [Double]) -> Set<Int> {
        guard !isEmpty else { return [] }
        return Set(zip(starts, durations).enumerated().compactMap { index, segment in
            let end = segment.0 + segment.1
            return ranges.contains { segment.0 >= $0.lowerBound + Self.lead && end <= $0.upperBound - Self.tail } ? index : nil
        })
    }

    /// Сколько секунд плееру просить вперёд, чтобы не залезть во вставку.
    public func forwardBuffer(at time: Double, normal: Double) -> Double {
        guard let next = ranges.first(where: { $0.upperBound > time }) else { return normal }
        return min(normal, max(1, (next.lowerBound - time).rounded(.down)))
    }
}

extension HLSCachingProxy {
    /// Может прийти и раньше, и позже начала ролика.
    public func skip(_ parts: SkippedParts, video: String) {
        guard skipped.video != video || skipped.parts != parts else { return }
        skipped = (video, parts)
        notifyProgress()
    }

    /// Только боевой режим: в остальных ролик скачивается целиком.
    func skippedIndices(_ playlist: Playlist) -> Set<Int> {
        guard let session, session.direct != nil, playlist.isFinite, session.video == skipped.video else { return [] }
        return skipped.parts.indices(starts: playlist.starts, durations: playlist.durations)
    }

    /// Начала сегментов по времени прослушивания: вставки в запас не засчитываются.
    static func heardStarts(durations: [Double], skipped: Set<Int>) -> [Double] {
        var time = 0.0
        return durations.indices.map { index in
            defer { if !skipped.contains(index) { time += durations[index] } }
            return time
        }
    }
}
