import Foundation

/// Ущелье, по которому летит камера: куда оно сворачивает и как поднимается дно.
/// Периоды подобраны так, что узор холмов и поворотов не повторяется минутами.
enum Canyon {
    /// Столько отметок пути получает видеочип и через сколько они стоят.
    static let markCount = 200, markStep = 0.25, markStart = -8.0

    static func center(_ z: Double) -> Double { 2.5 * sin(z * 0.17) + 1.05 * sin(z * 0.31 + 2) + 0.28 * sin(z * 0.67) }
    static func floor(_ z: Double) -> Double { 0.72 * sin(z * 0.43) + 0.52 * sin(z * 0.23 + 1.3) + 0.20 * sin(z * 0.89 + 0.4) }
}

/// Как летит камера: огибает повороты с креном, ныряет в ложбины и заранее набирает высоту перед холмом.
struct CanyonFlight {
    /// Сколько пройдено вдоль ущелья.
    private(set) var z = 0.0
    private(set) var x: Double, y: Double
    /// Куда смотрит нос, в радианах: вправо, вверх и крен вправо.
    private(set) var yaw = 0.0, pitch = 0.0, roll = 0.0
    private(set) var speed = 2.0
    private var drift = 0.0, climb = 0.0
    /// При «Уменьшении движения» ущелье почти прямое и ровное.
    private let bend: Double

    init(calm: Bool = false) {
        bend = calm ? 0.08 : 1
        (x, y) = (Canyon.center(0) * bend, Canyon.floor(0) * bend + 1.1)
    }

    /// Отметки пути вокруг камеры: середина ущелья и высота дна.
    var marks: [SIMD2<Float>] {
        (0..<Canyon.markCount).map { index in
            let at = z + Canyon.markStart + Double(index) * Canyon.markStep
            return SIMD2(Float(center(at)), Float(floor(at)))
        }
    }

    private func center(_ z: Double) -> Double { Canyon.center(z) * bend }
    private func floor(_ z: Double) -> Double { Canyon.floor(z) * bend }

    mutating func advance(by step: Double, energy: Double, flash: Double) {
        guard step > 0 else { return }
        // Вниз разгоняется, в гору теряет ход, голос прибавляет газу.
        let pace = max(1.9 + 3.0 * energy + 1.1 * flash - 1.6 * climb / speed, 1.2)
        speed += (pace - speed) * share(step, 0.45)
        z += speed * step

        // Пружины вместо жёсткого следования: у полёта есть вес.
        drift += ((center(z + 0.5) - x) * 13 - drift * 6.6) * step
        x += drift * step
        let clear = 1.02 + 0.30 * bend * sin(z * 0.11 + 1), hill = [0.2, 0.7, 1.2, 1.8].map { floor(z + $0) }.max() ?? 0
        climb += ((hill + clear - y) * 26 - climb * 9) * step
        y = max(y + climb * step, floor(z) + 0.62)

        let turn = yaw, ahead = 3.2
        yaw += (atan2(center(z + ahead) - x, ahead) - yaw) * share(step, 0.22)
        let look = atan2(floor(z + ahead) + clear * 0.62 - y, ahead) * 1.25 - 0.05
        pitch += (min(max(look, -0.42), 0.30) - pitch) * share(step, 0.20)
        let bank = min(max((yaw - turn) / step * 0.95, -0.5), 0.5) * min(bend * 4, 1)
        roll += (bank - roll) * share(step, 0.30)
    }

    private func share(_ step: Double, _ settle: Double) -> Double { 1 - exp(-step / settle) }
}
