import Foundation
import simd

/// Решает, что рою делать дальше: когда сменить фигуру, вокруг чего и на сколько кувыркнуться.
/// Случай каждый раз берётся у системы, поэтому одинаковых выступлений не бывает.
struct SwarmDirector {
    private(set) var act: SwarmAct
    private(set) var before: SwarmAct
    /// Секунд с начала нынешней фигуры.
    private(set) var age = 0.0
    private(set) var pose = simd_quatd(angle: 0, axis: SIMD3(0, 1, 0))
    /// Вокруг чего и как быстро рой сейчас крутится, радиан в секунду.
    private(set) var spin = SIMD4<Float>(0, 1, 0, 0)
    /// Секунд с последнего удара и его сила: от него по рою бежит волна.
    private(set) var sinceShock = 10.0
    private(set) var shock: Float = 0
    /// Камера то подлетает, то отходит.
    private(set) var distance = 4.2

    private struct Flip { var axis: SIMD3<Double>, angle: Double, length: Double, done = 0.0 }
    private var flip: Flip?
    private var settled = simd_quatd(angle: 0, axis: SIMD3(0, 1, 0))
    private var sinceFlip = 0.0
    private var sway = 0.0, swayRate = 0.5, goal = 4.2
    private var recent: [Int32] = []
    private let isCalm: Bool, temper: SwarmTemper
    private var luck: any RandomNumberGenerator

    private static let memory = 7

    init(calm: Bool = false, temper: SwarmTemper = .flow, luck: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        var luck = luck
        (isCalm, self.temper) = (calm, temper)
        act = .random(avoiding: [], calm: calm, temper: temper, using: &luck)
        before = act
        recent = [act.main.kind]
        sway = .random(in: 0..<(2 * .pi), using: &luck)
        self.luck = luck
    }

    mutating func advance(by step: Double, energy: Float, flash: Float, hit: Float) {
        age += step
        sinceShock += step
        sinceFlip += step
        if hit > temper.threshold, sinceShock > temper.shockRest { (sinceShock, shock) = (0, min(hit * 1.4, 1)) }
        // Громкий удар меняет фигуру раньше срока, но не каждый: иначе ничего нельзя было бы разглядеть.
        let struck = sinceShock == 0
        if age > act.length || struck && age > temper.shortest * (isCalm ? 4 : 1) && chance(temper.changes) { change() }
        if !isCalm, flip == nil, sinceFlip > temper.flipRest, struck && chance(0.45) || sinceFlip > 7 { tumble(shock) }
        turn(step, energy: Double(energy))
        distance += (goal - 0.35 * Double(flash) - distance) * (1 - exp(-step / 1.1))
    }

    private mutating func change() {
        before = act
        act = .random(avoiding: recent, calm: isCalm, temper: temper, using: &luck)
        if temper.mutates > 0, chance(temper.mutates) {
            // Тот же вид с новыми числами: узор перестраивается, а фигура узнаётся.
            act.main = before.main
            act.main.reshape(using: &luck)
        }
        recent = Array((recent + [act.main.kind]).suffix(Self.memory))
        age = 0
        goal = .random(in: 3.5...4.9, using: &luck)
        swayRate = .random(in: 0.25...0.75, using: &luck) * (chance(0.5) ? 1 : -1)
        if !isCalm, flip == nil, chance(temper.flips) { tumble(0.5) }
    }

    private mutating func tumble(_ force: Float) {
        func part(_ limit: Double) -> Double { .random(in: -limit...limit, using: &luck) }
        // Ряд фигур переворачивается вдоль самого себя: поперёк он улетел бы за экран.
        let isRow = act.main.copies > 1 || temper.isWide
        let axis = SIMD3<Double>(isRow ? 1 : part(1), part(isRow ? 0.15 : 1), part(isRow ? 0.15 : 0.7))
        guard length(axis) > 0.2 else { return }
        let turns: Double = [1.0, 1, 1, 2, 0.5].randomElement(using: &luck) ?? 1
        let angle: Double = turns * 2 * .pi * (chance(0.5) ? 1 : -1)
        let haste: Double = temper.haste * .random(in: 0.85...1.3, using: &luck) * (1.2 - 0.3 * Double(force))
        flip = Flip(axis: normalize(axis), angle: angle, length: (0.9 + 0.75 * turns) * haste)
        sinceFlip = 0
    }

    private mutating func turn(_ step: Double, energy: Double) {
        // После неполного кувырка рой сам выравнивается: ряд и сердце быстро, шару спешить некуда.
        let isStrict = temper.isWide || act.main.copies > 1 || SwarmFigure.Kind(rawValue: act.main.kind)?.isUpright == true
        settled = simd_slerp(settled, simd_quatd(angle: 0, axis: SIMD3(0, 1, 0)), 1 - exp(-step / (isStrict ? 0.8 : 5)))
        sway += step * swayRate * temper.rush.lowerBound * (0.5 + 1.3 * energy) * (isCalm ? 0.3 : 1)
        // Плавное покачивание видно всегда: без него объём не читается.
        let wide = temper.isWide ? 0.24 : act.main.copies > 1 ? 0.42 : 0.95
        let base = simd_quatd(angle: wide * sin(sway), axis: SIMD3(0, 1, 0)) * simd_quatd(angle: 0.38 * sin(sway * 0.71 + 1), axis: SIMD3(1, 0, 0))
        var whirl = simd_quatd(angle: 0, axis: SIMD3(0, 1, 0))
        spin = SIMD4(0, 1, 0, 0)
        if var now = flip {
            now.done = min(now.done + step / now.length, 1)
            let t = now.done, eased = t * t * t * (t * (t * 6 - 15) + 10)
            whirl = simd_quatd(angle: now.angle * eased, axis: now.axis)
            spin = SIMD4(SIMD3<Float>(now.axis), Float(now.angle / now.length * 30 * t * t * (t - 1) * (t - 1)))
            flip = now
            if t >= 1 {
                settled = simd_normalize(whirl * settled)
                (flip, whirl) = (nil, simd_quatd(angle: 0, axis: SIMD3(0, 1, 0)))
            }
        }
        pose = simd_normalize(base * whirl * settled)
    }

    private mutating func chance(_ part: Double) -> Bool { Double.random(in: 0..<1, using: &luck) < part }
}
