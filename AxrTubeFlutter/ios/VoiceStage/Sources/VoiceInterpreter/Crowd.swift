import AxrInterpreter
import Foundation
import VoiceScript

/// Слушает звук ролика из файла и рассказывает, кто когда говорил. Модель NVIDIA, весь счёт на самом iPhone. Одна работа за раз.
public final class Crowd: @unchecked Sendable {
    private let work = DispatchQueue(label: "axr.crowd", qos: .utility)
    private let lock = NSLock()
    private var turn = 0
    private var away = false
    /// Столько звука подаётся за раз, секунды.
    private static let portion = 5

    public init() {}

    /// Приложение свёрнуто: iPhone закрывает тех, кто в это время занимает процессор целиком.
    public var isAway: Bool {
        get { lock.withLock { away } }
        set { lock.withLock { away = newValue } }
    }

    /// `news` — что изменилось и до какого места, в миллисекундах, звук прослушан. `false` — не вышло или остановили.
    public func hear(_ file: URL, model: String, news: @escaping @Sendable (_ lines: String, _ place: Int) -> Void) async -> Bool {
        let mine = lock.withLock {
            turn += 1
            return turn
        }
        return await withCheckedContinuation { answer in
            work.async {
                let isOn = { self.lock.withLock { self.turn == mine } }
                answer.resume(returning: isOn() && autoreleasepool { (try? self.listen(file, model, news, isOn)) ?? false })
            }
        }
    }

    public func stop() { lock.withLock { turn += 1 } }

    private func listen(_ file: URL, _ model: String, _ news: (String, Int) -> Void, _ isOn: () -> Bool) throws -> Bool {
        guard let crowd = axr_crowd_open(model) else { return false }
        defer { axr_crowd_close(crowd) }
        var hold: [Float] = [], place = 0, isFine = true
        func pass(_ sound: [Float]) -> Bool {
            let effort = Effort()
            guard let lines = Ear.text(axr_crowd_hear(crowd, sound, sound.count, UInt32(Ear.rate))) else { return false }
            place += sound.count
            news(lines, place * 1000 / Ear.rate)
            // Голос ролика важнее: свёрнутому приложению процессора едва хватает на него.
            Effort.rest(effort.spent * 8) { self.isAway && isOn() }
            return isOn()
        }
        try Ear.read(file) { part in
            hold += part
            guard hold.count >= Self.portion * Ear.rate else { return isOn() }
            isFine = pass(hold)
            hold = []
            return isFine
        }
        return isFine && isOn() && (hold.isEmpty || pass(hold)) && place > 0 && pass([])
    }
}
