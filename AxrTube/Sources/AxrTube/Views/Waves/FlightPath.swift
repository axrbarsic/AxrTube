import Foundation

/// Как летит камера: кренится в поворот, уходит вбок, ныряет и набирает высоту.
/// Голос прибавляет скорости, а узор манёвров не повторяется минутами.
struct FlightPath: Equatable {
    private(set) var time = 0.0

    /// Крен в радианах: плюс — вправо, левый край горизонта опускается.
    var roll: Float { Float(0.27 * turn) }
    /// Куда смотрит нос, в долях дальности: чуть вперёд поворота.
    var yaw: Float { Float(0.24 * turn) }
    /// Насколько камера ушла вбок от середины волн.
    var side: Float { Float(-0.95 * (0.62 / 0.50 * cos(time * 0.50) + 0.38 / 0.83 * cos(time * 0.83 + 1.1))) }
    /// Высота полёта: единица — обычная.
    var height: Float { Float(1 + 0.30 * (0.6 * sin(time * 0.41 + 2) + 0.4 * sin(time * 0.73))) }
    /// Где горизонт относительно обычного: набор высоты задирает нос, и горизонт уходит вниз.
    var pitch: Float { Float(-0.20 * (0.6 * cos(time * 0.41 + 2) + 0.4 * cos(time * 0.73))) }

    private var turn: Double { 0.62 * sin(time * 0.50) + 0.38 * sin(time * 0.83 + 1.1) }

    mutating func advance(by step: Double, energy: Float) { time += step * (0.75 + 1.0 * Double(energy)) }
}
