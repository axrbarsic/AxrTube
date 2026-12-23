import Foundation

/// Из чего вылеплено облако: крупные шары, на них средние, на средних мелкие, как у настоящего кучевого.
enum CloudShape {
    /// Середина и радиус шара.
    typealias Puff = SIMD4<Float>

    static let puffs: [Puff] = {
        var random = Random(state: 0x51F0_9A3D)
        var all: [Puff] = []
        // Две башни разной высоты: ровная горка выглядела бы нарисованной.
        let bodies: [Puff] = [
            Puff(-1.02, -0.24, 0.02, 0.17), Puff(-0.80, -0.16, -0.10, 0.24), Puff(-0.55, -0.05, 0.08, 0.31),
            Puff(-0.32, 0.05, -0.04, 0.33), Puff(-0.13, 0.17, 0.05, 0.24), Puff(-0.02, -0.06, -0.14, 0.33),
            Puff(0.24, -0.08, 0.06, 0.30), Puff(0.48, 0.03, -0.06, 0.30), Puff(0.74, -0.11, 0.04, 0.26),
            Puff(0.96, -0.21, -0.03, 0.18), Puff(1.14, -0.28, 0.03, 0.11),
        ]
        for body in bodies {
            all.append(body)
            for _ in 0..<10 {
                let middle = bud(on: body, size: 0.36...0.58, lift: 0.35, &random)
                all.append(middle)
                for _ in 0..<4 { all.append(bud(on: middle, size: 0.34...0.56, lift: 0.25, &random)) }
            }
        }
        return all
    }()

    /// Шар поменьше на поверхности большого. Облако растёт вверх, снизу оно ровнее.
    private static func bud(on body: Puff, size: ClosedRange<Float>, lift: Float, _ random: inout Random) -> Puff {
        let turn = random.next() * 2 * Float.pi, up = min(max(random.next() * 2 - 1 + lift, -0.75), 1)
        let flat = (1 - up * up).squareRoot(), reach = body.w * 0.82
        let radius = body.w * (size.lowerBound + (size.upperBound - size.lowerBound) * random.next())
        return Puff(body.x + cos(turn) * flat * reach, body.y + up * reach, body.z + sin(turn) * flat * reach, radius)
    }

    /// Одно и то же облако при каждом запуске.
    private struct Random {
        var state: UInt32
        mutating func next() -> Float {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return Float(state >> 8) / Float(1 << 24)
        }
    }
}
