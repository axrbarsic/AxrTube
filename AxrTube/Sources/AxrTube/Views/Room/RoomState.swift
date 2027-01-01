import Foundation

/// Куда повёрнута комната и где сейчас волна от удара.
struct RoomState {
    private(set) var time = 0.0
    private(set) var turn = SIMD2<Float>()
    /// Волна идёт от ближнего к дальнему: 0 — её нет, 1 — ушла.
    private(set) var sweep: Float = 0
    /// Насколько рельеф от нейросети сменил временный.
    private(set) var ready: Float = 0
    /// Спокойное дыхание, когда ничего не звучит.
    var rest: Float { 0.16 + 0.12 * Float(sin(time * 1.3)) }
    private var finger = SIMD2<Float>(), held = SIMD2<Float>()
    private var isHeld = false, wasHit = false
    /// Дальше комната повернулась бы изнанкой.
    private static let farthest: Float = 0.34

    /// Ведут пальцем: доли экрана от места касания.
    mutating func drag(_ shift: SIMD2<Float>?) {
        isHeld = shift != nil
        if let shift { held = Self.limited(SIMD2(shift.x, -shift.y) * 0.9) }
    }

    mutating func advance(by elapsed: Double, level: Float, hit: Float, hasDepth: Bool, calm: Bool) {
        let elapsed = min(max(elapsed, 0), 0.05), share = Float(1 - exp(-elapsed / 0.12))
        time += elapsed * (calm ? 0.3 : 1)
        ready += ((hasDepth ? 1 : 0) - ready) * Float(1 - exp(-elapsed / 0.5))
        finger += ((isHeld ? held : SIMD2()) - finger) * share
        let sway: Float = calm ? 0 : 1
        turn = finger + SIMD2(Float(sin(time * 0.55)) * 0.10, Float(sin(time * 0.38)) * 0.05) * sway
        if sweep > 0 {
            sweep += Float(elapsed) / 0.9
            if sweep >= 1 { sweep = 0 }
        }
        let isHit = hit > 0.35
        if isHit, !wasHit, sweep == 0, !calm { sweep = 0.001 }
        wasHit = isHit
    }

    private static func limited(_ turn: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(min(max(turn.x, -farthest), farthest), min(max(turn.y, -farthest), farthest))
    }
}
