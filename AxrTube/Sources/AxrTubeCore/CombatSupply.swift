import Foundation

/// Сколько звука уже лежит на телефоне.
public struct CombatSupply: Equatable, Sendable {
    /// Секунды, которые доиграют без сети.
    public let ahead: Double
    /// Доля ролика, 0…1.
    public let fraction: Double

    public init(ranges: [ClosedRange<Double>], time: Double, duration: Double, isComplete: Bool) {
        let end = ranges.first { $0.lowerBound <= time + 1 && $0.upperBound > time }?.upperBound
        ahead = max(0, (isComplete ? max(duration, time) : end ?? time) - time)
        let saved = ranges.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        fraction = isComplete ? 1 : duration > 0 ? min(max(saved / duration, 0), 1) : 0
    }
}
