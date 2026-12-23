import Foundation

/// Сколько кадров эффекта отправлено на экран, но ещё не показано.
/// У экрана три места: одно занято видимым кадром. Если занять остальные, следующий кадр остановил бы
/// всё приложение до освобождения места, и так на каждом кадре: 120 превращались в 80.
/// Поэтому при полной очереди кадр пропускается, и она рассасывается сама.
struct FrameQueue {
    private static let limit = 2
    /// Дольше кадр не показывают, только если экран погас или приложение ушло в фон.
    private static let forgotten = 0.1

    private(set) var skipped = 0
    private var waiting: Set<Int> = []
    private var number = 0
    private var lastSent = 0.0

    /// Есть ли место для нового кадра.
    mutating func hasRoom(at now: Double) -> Bool {
        if now - lastSent > Self.forgotten { waiting = [] }
        guard waiting.count >= Self.limit else { return true }
        skipped += 1
        return false
    }

    /// - Returns: номер кадра, по нему отмечают показ.
    mutating func send(at now: Double) -> Int {
        number += 1
        waiting.insert(number)
        lastSent = now
        return number
    }

    mutating func shown(_ number: Int) { waiting.remove(number) }
}
