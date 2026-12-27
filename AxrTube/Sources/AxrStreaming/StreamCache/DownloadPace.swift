import AxrYouTube
import Foundation

/// Сколько роликов качать сразу и когда притормозить. Дорожки идут параллельно, а адреса
/// спрашиваются по очереди: именно частые запросы адресов YouTube принимает за робота.
struct DownloadPace {
    static let together = 3
    var addressGap: TimeInterval = 1.5
    private static let suspicious = 4

    private(set) var pausedUntil: Date?
    /// Сколько раз YouTube просил остановиться. Пока не ноль, качаем по одному.
    private var strikes = 0
    private var failuresInARow = 0
    private var nextAddress = Date.distantPast
    /// Раньше этого YouTube не спрашивает никто, даже человек.
    private var nextProbe = Date.distantPast

    /// Сколько загрузок может идти вместе с новой. Просьбе пользователя всегда есть место сверх новинок, но после
    /// отказа и она ждёт: сотня роликов, спрошенных по одному, только продлила бы запрет. Раз в десять минут
    /// один ролик проверяет, не отпустило ли.
    func limit(isNews: Bool, isFree: Bool, now: Date = Date()) -> Int {
        if let pausedUntil, pausedUntil > now { return isNews || now < nextProbe ? 0 : 1 }
        guard isFree, strikes == 0 else { return 1 }
        return isNews ? Self.together : Self.together + 1
    }

    mutating func succeeded() { (strikes, failuresInARow) = (max(strikes - 1, 0), 0) }

    /// Подряд не даются разные ролики: дело уже не в них.
    mutating func failed(now: Date = Date()) {
        failuresInARow += 1
        if failuresInARow >= Self.suspicious { refused(now: now) }
    }

    /// Десять минут тишины, потом двадцать, сорок… до двух часов.
    mutating func refused(now: Date = Date()) {
        failuresInARow = 0
        nextProbe = now.addingTimeInterval(600)
        // Соседние загрузки получают тот же отказ: это один раз, а не три.
        if let pausedUntil, pausedUntil > now { return }
        strikes = min(strikes + 1, 5)
        pausedUntil = now.addingTimeInterval(min(600 * pow(2, Double(strikes - 1)), 7200))
    }

    /// Через сколько секунд можно спросить следующий адрес.
    mutating func addressTurn(now: Date = Date()) -> TimeInterval {
        let turn = max(now, nextAddress)
        nextAddress = turn.addingTimeInterval(addressGap)
        return turn.timeIntervalSince(now)
    }

    static func isRefusal(_ error: any Error) -> Bool {
        switch error {
        case APIError.ipBlocked, APIError.httpError(429): true
        default: false
        }
    }

    /// Связь пропала, а не сервер отказал: повторить можно сразу, как она вернётся.
    static func isLostNetwork(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        guard let code = (error as? URLError)?.code else { return false }
        return ![.badServerResponse, .noPermissionsToReadFile, .cannotParseResponse].contains(code)
    }
}
