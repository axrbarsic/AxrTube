/// Выравнивает громкость: далёкий голос поднимает, близкий не даёт испортить. Шагает по 10 мс.
/// То же, что `Gain.kt` для Android: менять вместе.
public struct Gain: Sendable {
    private static let step = 160, goal: Float = 0.12
    private let most: Float
    private var gain: Float = 1
    /// Громкость комнаты без речи.
    private var floor: Float = 0.002
    private var hold = 0
    /// Громкость последнего куска, от нуля до единицы: для полоски на экране.
    public private(set) var level: Float = 0

    public init(isQuiet: Bool = false) { most = isQuiet ? 12 : 5 }

    public mutating func apply(_ sound: [Float]) -> [Float] {
        var out = sound, loudest: Float = 0
        for from in stride(from: 0, to: sound.count, by: Self.step) {
            let part = sound[from..<min(sound.count, from + Self.step)], count = Float(part.count)
            let peak = part.reduce(1e-5) { max($0, abs($1)) }, loud = (part.reduce(0) { $0 + $1 * $1 } / count).squareRoot()
            loudest = max(loudest, loud)
            floor += (loud - floor) * (loud < floor ? 0.08 : 0.0006)
            if loud > max(0.0015, floor * 1.8) { hold = 18 }
            let isSpeech = hold > 0
            hold -= 1
            // В тишине не поднимаем: иначе шорохи стали бы словами.
            let goal = isSpeech ? min(max(Self.goal / max(loud, 1e-5), 0.45), most) : 1
            let next = min(0.93 / peak, gain + (goal - gain) * (goal < gain ? 0.45 : 0.055)), start = min(0.93 / peak, gain)
            for at in part.indices {
                out[at] = min(max(sound[at] * (start + (next - start) * Float(at + 1 - from) / count), -1), 1)
            }
            gain = next
        }
        level = min(1, loudest * 8)
        return out
    }
}
