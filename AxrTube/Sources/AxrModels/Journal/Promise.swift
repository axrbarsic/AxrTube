import Foundation

/// Обещание приложения пользователю: «нажали пуск — звук идёт», «ролик открыт — текст появился».
/// Причина поломки может быть любой, даже та, о которой никто не подумал: в журнал попадает сам факт,
/// что обещание не выполнено, и сколько это длилось.
package struct Promise: Sendable {
    package enum Outcome: Equatable, Sendable {
        case broken
        case restored(after: TimeInterval)
    }

    package let name: String
    /// Сколько можно подождать, прежде чем это станет глюком.
    package let patience: TimeInterval
    private var since: Date?
    private var isBroken = false

    package init(_ name: String, patience: TimeInterval) { (self.name, self.patience) = (name, patience) }

    /// О каждой поломке сообщается один раз, потом один раз о её конце.
    package mutating func check(isKept: Bool, at now: Date) -> Outcome? {
        if isKept {
            defer { reset() }
            return isBroken ? since.map { .restored(after: now.timeIntervalSince($0)) } : nil
        }
        guard let since else { self.since = now; return nil }
        guard !isBroken, now.timeIntervalSince(since) >= patience else { return nil }
        isBroken = true
        return .broken
    }

    /// Ждать больше нечего: ролик сменился, встал на паузу или приложение спало.
    package mutating func reset() { (since, isBroken) = (nil, false) }
}
