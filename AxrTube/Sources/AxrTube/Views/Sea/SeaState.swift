import Foundation

/// Что происходит с «Морем слов»: какая фраза поднялась, какое слово звучит и где палец.
struct SeaState {
    /// Две стаи искр: пока одна осыпается, другая уже складывает следующую фразу.
    struct Flock: Equatable {
        /// Сколько секунд назад фраза пошла вверх.
        var age: Float = 100
        /// Сколько секунд назад её отпустили; меньше нуля — ещё держится.
        var fallen: Float = 100
        /// Звучащее слово, плавно.
        var word: Float = -1
        fileprivate var goal: Float = -1
    }

    private(set) var flocks = [Flock(), Flock()]
    private(set) var current = 0
    /// Палец разгоняет искры: место на экране и сила.
    private(set) var touch = SIMD3<Float>()
    private var isTouched = false
    private(set) var time = 0.0
    private(set) var step = 0.0
    private var restless = 0.0

    var isSettled: Bool { restless <= 0 && !isTouched }

    /// Новая фраза встаёт на место прежней. Возвращает стаю, которой её отдать.
    mutating func raise() -> Int {
        scatter()
        current = 1 - current
        flocks[current] = Flock(age: 0, fallen: -1)
        restless = 3
        return current
    }

    /// Фразу дочитали: она распадается на искры.
    mutating func scatter() {
        guard flocks[current].fallen < 0 else { return }
        flocks[current].fallen = 0
        restless = 4
    }

    mutating func say(_ word: Int?) {
        let goal = Float(word ?? -1)
        guard flocks[current].goal != goal else { return }
        flocks[current].goal = goal
        restless = 3
    }

    mutating func touch(at point: CGPoint) {
        (touch.x, touch.y, isTouched) = (Float(point.x), Float(point.y), true)
    }

    mutating func release() { (isTouched, restless) = (false, 3) }

    mutating func advance(by elapsed: Double) {
        step = min(max(elapsed, 0), 1.0 / 30)
        time += step
        restless = max(0, restless - step)
        for index in flocks.indices {
            flocks[index].age = min(flocks[index].age + Float(step), 100)
            if flocks[index].fallen >= 0 { flocks[index].fallen = min(flocks[index].fallen + Float(step), 100) }
            flocks[index].word += (flocks[index].goal - flocks[index].word) * Float(1 - exp(-step / 0.05))
        }
        touch.z += ((isTouched ? 1 : 0) - touch.z) * Float(1 - exp(-step / 0.06))
    }
}
