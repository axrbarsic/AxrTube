import Foundation

/// Перевод пальца на полосе в долю ролика.
///
/// Касание переносит точно в указанное место. Если же взяться рядом с ползунком и повести,
/// он едет за пальцем без скачка в начале.
public struct ScrubGrip: Equatable, Sendable {
    /// Так далеко от ползунка его ещё можно взять, в точках.
    static let reach = 32.0
    /// Меньшее движение — дрожание пальца, а не перетаскивание.
    static let slop = 5.0

    private let start: Double
    private let offset: Double
    private var isDragging = false

    public init(finger: Double, knob: Double) {
        start = finger
        offset = abs(finger - knob) <= Self.reach ? knob - finger : 0
    }

    public mutating func fraction(finger: Double, width: Double) -> Double {
        if abs(finger - start) > Self.slop { isDragging = true }
        guard width > 0 else { return 0 }
        return min(max((isDragging ? finger + offset : finger) / width, 0), 1)
    }
}
