import Foundation

/// Сколько ролика уже просмотрено: доля для полоски и подпись в минутах.
public struct WatchedProgress: Equatable, Sendable {
    public let fraction: Double
    public let duration: TimeInterval

    /// Позиция с телефона точнее процента, который присылает YouTube.
    public init?(local: VideoStateStore.State?, video: Video) {
        let value = local.map { $0.isCompleted ? 1 : $0.watchedFraction } ?? video.watchProgress ?? 0
        guard value.isFinite, value > 0.01 else { return nil }
        fraction = min(value, 1)
        duration = local.map(\.duration).flatMap { $0 > 0 ? $0 : nil } ?? video.duration ?? 0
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
