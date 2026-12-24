import Foundation

/// Сколько ролика уже просмотрено: доля для полоски и подпись в минутах.
public struct WatchedProgress: Equatable, Sendable {
    public let fraction: Double
    public let duration: TimeInterval

    /// Верим только записи телефона. Процент от YouTube отмечал досмотренными ролики,
    /// которые здесь не открывали, и на разных страницах приходил разным.
    public init?(_ state: VideoStateStore.State?, length: TimeInterval?) {
        guard let state else { return nil }
        let value = state.isCompleted ? 1 : state.watchedFraction
        guard value.isFinite, value > 0.01 else { return nil }
        fraction = min(value, 1)
        duration = state.duration > 0 ? state.duration : length ?? 0
    }

    public var isFinished: Bool { fraction >= PlaybackPositionPolicy.completionFraction }

    public var label: String {
        isFinished ? shortLabel : "Просмотрено \(shortLabel)"
    }

    /// Для узкого места рядом с длительностью: "16 из 24 мин".
    public var shortLabel: String {
        if isFinished { return "Просмотрено" }
        guard duration >= 60 else { return "\(Int(fraction * 100)) %" }
        return "\(max(1, Int(fraction * duration / 60))) из \(Int((duration / 60).rounded())) мин"
    }
}
