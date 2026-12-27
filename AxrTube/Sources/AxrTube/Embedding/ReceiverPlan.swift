import Foundation

/// Что делать с телевизором дальше. Чистые правила: их проверяют тесты без телевизора.
struct ReceiverPlan: Equatable, Sendable {
    enum Stage: String, Sendable {
        /// Открыт список приёмников: источник для телевизора готовится заранее.
        case preparing
        case connecting, playing
        /// На приёмник идёт один звук: так просили, либо это колонка.
        case sound
        /// Приёмник выбран, но ни картинки, ни звука нет.
        case failed
    }

    struct Look: Equatable, Sendable {
        /// Система выбрала приёмник.
        var isExternal: Bool
        /// Картинку показывает приёмник.
        var hasPicture: Bool
        /// Время ролика идёт.
        var isMoving: Bool
        /// Человек хочет, чтобы ролик играл.
        var isWanted: Bool
        /// Источник с картинкой, который приёмник может взять сам.
        var isVideo: Bool
    }

    enum Step: Equatable, Sendable { case none, reopen, seek(TimeInterval) }

    /// Столько даём приёмнику на разгон и столько раз начинаем заново сами.
    static let patience: TimeInterval = 12, most = 2

    private(set) var stage: Stage?
    private(set) var attempts = 0
    private(set) var place: TimeInterval = 0
    private var since: TimeInterval = 0
    private var isCorrected = false
    /// Приёмник берёт только звук: второй раз картинку ему не предлагаем.
    private var takesSoundOnly = false

    /// Приёмнику нужен адрес YouTube: сервер внутри телефона ему не виден.
    var needsDirect: Bool { stage != nil && !takesSoundOnly }

    mutating func pickerOpened(at place: TimeInterval) {
        guard stage == nil else { return }
        (stage, self.place, takesSoundOnly) = (.preparing, place, false)
    }

    /// `true` — приёмник появился, источник надо проверить.
    mutating func connected(now: TimeInterval, at place: TimeInterval) -> Bool {
        guard stage == nil || stage == .preparing else { return false }
        if stage == nil { (self.place, takesSoundOnly) = (place, false) }
        (stage, attempts, since, isCorrected) = (.connecting, 0, now, false)
        return true
    }

    mutating func disconnected() { stage = nil }

    /// Открыт другой ролик или то же место заново.
    mutating func opened(now: TimeInterval, at place: TimeInterval) {
        (self.place, since, attempts, isCorrected) = (place, now, 0, false)
        if let stage, stage != .preparing { self.stage = .connecting }
    }

    mutating func sought(to place: TimeInterval) { (self.place, isCorrected) = (place, false) }

    mutating func retry(now: TimeInterval) { (stage, attempts, since, takesSoundOnly) = (.connecting, 0, now, false) }

    /// Раз в секунду, пока приёмник выбран.
    mutating func look(_ look: Look, at time: TimeInterval, now: TimeInterval) -> Step {
        guard look.isExternal, stage != nil, stage != .preparing else { return .none }
        guard look.isWanted else { since = now; return .none }
        let isRight = look.hasPicture || !look.isVideo || takesSoundOnly
        if look.isMoving, isRight {
            // Телевизор при подключении иногда начинает ролик сначала.
            if time < place - 8, !isCorrected {
                isCorrected = true
                return .seek(place)
            }
            (stage, since, place) = (look.hasPicture ? .playing : .sound, now, max(0, time))
            return .none
        }
        guard now - since > Self.patience else { return .none }
        // Звук идёт, а картинки нет: колонке хватит одной проверки.
        if look.isMoving, attempts >= 1 {
            (stage, takesSoundOnly, since) = (.sound, true, now)
            return .none
        }
        guard attempts < Self.most else { stage = .failed; return .none }
        attempts += 1
        since = now
        stage = .connecting
        return .reopen
    }
}
