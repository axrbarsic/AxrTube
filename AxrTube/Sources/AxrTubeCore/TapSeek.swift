import Foundation

/// Перемотка касаниями по краям картинки: два касания дают 10 секунд, каждое следующее ещё 10.
public struct TapSeek: Equatable, Sendable {
    public static let step = 10
    /// Столько после прошлой перемотки ждём ещё одного касания.
    public static let window: TimeInterval = 0.8

    private var total = 0
    private var last: TimeInterval?

    public init() {}

    /// Одиночное касание сейчас продолжает перемотку, а не прячет кнопки.
    public func isRunning(at now: TimeInterval) -> Bool {
        last.map { now - $0 < Self.window } ?? false
    }

    /// Возвращает, сколько всего перемотано подряд в эту сторону: это число видно на экране.
    public mutating func add(forward: Bool, at now: TimeInterval) -> Int {
        if !isRunning(at: now) || (total > 0) != forward { total = 0 }
        total += forward ? Self.step : -Self.step
        last = now
        return total
    }
}
