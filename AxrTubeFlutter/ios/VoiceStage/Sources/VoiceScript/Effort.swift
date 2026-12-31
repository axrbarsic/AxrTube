import Foundation

/// Сколько приложение работало на самом деле. Свёрнутое приложение iPhone замораживает посреди дела,
/// и по обычным часам фраза «готовилась» бы несколько минут.
public struct Effort: Sendable {
    private let wall: TimeInterval, own: TimeInterval

    public init() { (wall, own) = (ProcessInfo.processInfo.systemUptime, Self.processor) }

    public var spent: TimeInterval { Self.real(wall: ProcessInfo.processInfo.systemUptime - wall, own: Self.processor - own) }

    static func real(wall: TimeInterval, own: TimeInterval) -> TimeInterval { max(0, min(wall, own)) }

    /// Процессорное время всех потоков: пока приложение заморожено, оно стоит.
    private static var processor: TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9 }

    /// Отдых короткими шагами: как только он не нужен, работа идёт дальше.
    public static func rest(_ time: TimeInterval, while isNeeded: () -> Bool) {
        var left = time
        while left > 0, isNeeded() {
            Thread.sleep(forTimeInterval: min(left, 0.1))
            left -= 0.1
        }
    }
}
