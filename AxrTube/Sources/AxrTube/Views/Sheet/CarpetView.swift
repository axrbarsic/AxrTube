import CoreGraphics
import simd

/// Как ковёр из стенограммы лежит в пространстве: откуда прилетает, где его читают и куда уходит.
/// Размеры ковра в точках, вдоль него ноль у горизонта.
struct CarpetView: Equatable {
    /// Насколько строка у горизонта меньше звучащей и насколько крупнее та, что уже под ногами.
    static let farthest: Float = 0.24, closest: Float = 3.4
    /// Наклон: такой доле ширины буквы равна её высота на звучащей строке.
    private static let tilt: Float = 0.75

    let window: SIMD2<Float>
    /// Высота горизонта и звучащей строки на экране.
    let horizon: Float, reading: Float
    /// Крен и сдвиг точки, откуда прилетает ковёр: камера летит так же, как над «Волнами 3D», только мягче.
    let roll: Float, side: Float

    init(window: SIMD2<Float>, path: FlightPath? = nil) {
        self.window = window
        let level = 1 - (path?.height ?? 1), pitch = path?.pitch ?? 0
        horizon = window.y * (0.13 - pitch * 0.45)
        reading = window.y * (0.70 - pitch * 0.12 - level * 0.16)
        (roll, side) = ((path?.roll ?? 0) * 0.42, -(path?.yaw ?? 0) * window.x * 0.9)
    }

    /// От глаз до звучащей строки.
    var distance: Float { window.y * 0.57 / Self.tilt }
    /// Где на ковре лежит звучащая строка.
    var rest: Float { distance * (1 / Self.farthest - 1) }
    var plane: SIMD2<Float> { SIMD2(window.x, rest + distance * (1 - 1 / Self.closest)) }

    /// Место на ковре под точкой экрана.
    func ground(_ point: CGPoint) -> CGPoint {
        // Сначала крен обратно, затем вглубь.
        let away = SIMD2(Float(point.x), Float(point.y)) - window / 2
        let flat = SIMD2(away.x * cos(roll) - away.y * sin(roll), away.x * sin(roll) + away.y * cos(roll)) + window / 2
        let scale = min(max((flat.y - horizon) / (reading - horizon), Self.farthest), Self.closest)
        let x = window.x / 2 + (flat.x - side * (1 - scale) - window.x / 2) / scale
        return CGPoint(x: CGFloat(x), y: CGFloat(rest - distance * (1 / scale - 1)))
    }
}
