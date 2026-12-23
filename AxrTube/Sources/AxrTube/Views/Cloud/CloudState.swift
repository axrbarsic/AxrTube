import Foundation

/// Полёт сквозь облако символов. Дирижирует звук: ведёт камеру, рождает сгустки и ударяет изнутри.
struct CloudState {
    /// Глубина видимого облака и сколько отпечатков громкости лежит вдоль неё.
    static let depth = 6.0, slotCount = 96
    /// Здесь, вдали, рождается то, что звучит сейчас.
    static let birth = 0.72
    static let blastCount = 4
    /// Чаще этого удары слились бы в сплошную вспышку.
    private static let blastGap = 0.16, blastLife = 1.3

    struct Blast: Equatable {
        var x: Float, y: Float
        /// Место вдоль пути, а не от камеры: облако пролетает мимо удара.
        var z: Double
        var power: Float
        var age = 0.0
    }

    /// Сколько пролетели, в единицах глубины облака.
    private(set) var travel = 0.0
    private(set) var speed = 0.0
    /// Громкость, застывшая в облаке: каждое слово летит на зрителя своим сгустком.
    private(set) var heard = [Float](repeating: 0, count: slotCount)
    private(set) var blasts: [Blast] = []
    /// Сколько в звуке шипящего: 0 у гласных, 1 у «с» и «ш».
    private(set) var hiss: Float = 0
    /// Сколько голоса было за последнюю секунду: в долгой тишине облако редеет и гаснет.
    private(set) var energy: Float = 0
    /// Ход мелькания символов.
    private(set) var flicker = 0.0
    private var sinceBlast = 1.0
    private var turn = 0

    mutating func advance(_ fog: FogState) {
        let step = fog.step, level = Double(fog.level), presence = Double(fog.presence)
        let wanted = (0.12 + 1.15 * level * level + 1.3 * Double(fog.hit)) * presence
        // Разгон быстрее торможения: на слово камера рвётся вперёд, в паузе плавно зависает.
        speed += (wanted - speed) * (1 - exp(-step / (wanted > speed ? 0.09 : 0.4)))
        let before = travel
        travel += speed * step / Self.depth
        imprint(fog.level * fog.presence, from: before, to: travel)

        let voice = fog.level * fog.presence
        energy += (voice - energy) * Float(1 - exp(-step / (voice > energy ? 0.12 : 0.9)))
        let sharp = Self.sharpness(fog.waves.prefix(FogState.waveCount)) * min(1, fog.level * 2.5) * fog.presence
        hiss += (sharp - hiss) * Float(1 - exp(-step / 0.05))
        flicker += step * (0.25 + 9 * Double(hiss) + 4 * Double(fog.hit)) * presence
        strike(fog, step)
    }

    private mutating func imprint(_ level: Float, from: Double, to: Double) {
        let count = Double(Self.slotCount)
        let first = Int((from + Self.birth) * count), last = Int((to + Self.birth) * count)
        for slot in first...max(first, last) {
            let index = slot % Self.slotCount
            heard[index] = slot == first ? max(heard[index], level) : level
            // Дальше места рождения ещё ничего не звучало.
            heard[(index + 1) % Self.slotCount] = 0
        }
    }

    private mutating func strike(_ fog: FogState, _ step: Double) {
        sinceBlast += step
        for index in blasts.indices { blasts[index].age += step }
        blasts.removeAll { $0.age > Self.blastLife }
        guard fog.hit > 0.16, sinceBlast > Self.blastGap else { return }
        sinceBlast = 0
        turn += 1
        // Золотой угол: удары ложатся в разные места и не повторяются по кругу.
        let angle = Double(turn) * 2.39996
        if blasts.count == Self.blastCount { blasts.removeFirst() }
        blasts.append(Blast(x: Float(cos(angle) * 0.9), y: Float(sin(angle) * 0.45),
                            z: travel + 0.34 + 0.1 * sin(angle * 1.7), power: min(1, 0.35 + fog.hit)))
    }

    /// Чем чаще волна меняет направление, тем звук резче.
    static func sharpness(_ wave: ArraySlice<Float>) -> Float {
        var change: Float = 0, size: Float = 0
        for index in wave.indices.dropFirst() {
            change += abs(wave[index] - wave[index - 1])
            size += abs(wave[index])
        }
        return size > 0.2 ? min(max(change / size - 0.35, 0) / 0.9, 1) : 0
    }
}
