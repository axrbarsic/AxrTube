import Foundation

/// Тип сети, на который опирается «Экономия трафика» для играющего ролика.
/// Кратковременный скачок Wi-Fi ↔ сотовая не должен пересобирать поток:
/// каждая пересборка слышна как провал звука.
public struct MobilePathSettler: Equatable, Sendable {
    public static let settleTime: TimeInterval = 15
    /// Принятое значение; `nil` — ролик только открыт и ещё ничего не решено.
    public private(set) var settled: Bool?
    private var changedAt: Date?

    public init() {}

    public mutating func reset() { self = Self() }

    /// `true` — сеть действительно сменилась и поток пора привести к ней.
    /// Картинку в фоне никто не видит, поэтому к видео возвращаемся на экране.
    public mutating func observe(isMobile: Bool, isForeground: Bool, now: Date) -> Bool {
        guard let settled else { self.settled = isMobile; return false }
        guard settled != isMobile else { changedAt = nil; return false }
        let since = changedAt ?? now
        changedAt = since
        guard now.timeIntervalSince(since) >= Self.settleTime, isMobile || isForeground else { return false }
        self.settled = isMobile
        changedAt = nil
        return true
    }
}
