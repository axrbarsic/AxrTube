import Foundation

/// С какого места продолжать ролик и когда он считается просмотренным.
public enum PlaybackPositionPolicy {
    public static let completionFraction = 0.95
    public static let completionRemainingSeconds: TimeInterval = 10

    private static func isKnown(_ duration: TimeInterval) -> Bool { duration.isFinite && duration > 0 }

    /// Позиция для показа. Пока длина неизвестна, верим самой позиции.
    public static func displayedPosition(observed: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard observed.isFinite else { return 0 }
        return max(0, isKnown(duration) ? min(observed, duration) : observed)
    }

    public static func isCompleted(position: TimeInterval, duration: TimeInterval) -> Bool {
        guard position.isFinite, isKnown(duration) else { return false }
        return position >= duration * completionFraction || position >= duration - completionRemainingSeconds
    }

    /// Просмотренный ролик начинается сначала. Полсекунды в конце оставлены,
    /// чтобы он не закончился сразу после открытия.
    public static func restoredPosition(state: VideoStateStore.State, actualDuration: TimeInterval) -> TimeInterval {
        guard isKnown(actualDuration), state.position.isFinite, !state.isCompleted else { return 0 }
        return max(0, min(state.position, actualDuration - 0.5))
    }

    /// При переподключении AirPlay плеер на миг сообщает ноль. Настоящая перемотка
    /// к началу сперва меняет `current`, поэтому такой ноль можно отбросить.
    public static func reconciledObservedPosition(observed: TimeInterval, current: TimeInterval) -> TimeInterval {
        guard observed.isFinite, observed >= 0 else { return max(0, current) }
        let isRouteGlitch = observed < 0.05 && current.isFinite && current > 1
        return isRouteGlitch ? current : observed
    }
}
