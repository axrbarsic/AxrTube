import Foundation

/// Что туман помнит между кадрами: сглаженную громкость, след луча и насколько он ещё не рассеялся.
struct FogState {
    static let barCount = 48, waveCount = 128, trailCount = 6
    /// Через столько секунд луч оставляет новый отпечаток.
    private static let trailStep = 0.045

    private(set) var bars = [Float](repeating: 0, count: barCount)
    /// Подряд: нынешний луч, затем отпечатки от свежего к старому.
    private(set) var waves = [Float](repeating: 0, count: waveCount * trailCount)
    private(set) var energy: Float = 0
    private(set) var presence: Float = 0
    private(set) var time = 0.0
    private var sincePrint = 0.0

    /// Рассеялся до конца: рисовать больше нечего.
    var isSettled: Bool { presence < 0.004 }

    /// - Parameter calm: «Уменьшение движения»: туман почти стоит.
    mutating func advance(by step: Double, bars newBars: [Float], wave: [Float], isPlaying: Bool, calm: Bool) {
        let step = min(max(step, 0), 0.1)
        time += step * (calm ? 0.25 : 1)
        let heard = isPlaying && !newBars.isEmpty
        presence += ((heard ? 1 : 0) - presence) * Self.share(step, heard ? 0.35 : 0.9)

        let target = heard ? Self.resample(newBars, to: Self.barCount) : [Float](repeating: 0, count: Self.barCount)
        for index in bars.indices {
            // Поднимается быстро, оседает медленно: так ведёт себя настоящий дым.
            let rises = target[index] > bars[index]
            bars[index] += (min(max(target[index], 0), 1) - bars[index]) * Self.share(step, rises ? 0.06 : 0.32)
        }
        energy = bars.reduce(0, +) / Float(bars.count)

        sincePrint += step
        if sincePrint >= Self.trailStep {
            sincePrint = 0
            waves.replaceSubrange(Self.waveCount..., with: Array(waves[..<(waves.count - Self.waveCount)]))
        }
        let line = heard && wave.count > 1 ? Self.resample(wave, to: Self.waveCount) : [Float](repeating: 0, count: Self.waveCount)
        for index in line.indices {
            waves[index] += (min(max(line[index], -1), 1) - waves[index]) * Self.share(step, heard ? 0.03 : 0.25)
        }
    }

    /// Доля пути до цели за `step`: одинаково плавно при любой частоте кадров.
    private static func share(_ step: Double, _ settle: Double) -> Float { Float(1 - exp(-step / settle)) }

    static func resample(_ values: [Float], to count: Int) -> [Float] {
        guard let last = values.last, values.count > 1 else { return Array(repeating: values.first ?? 0, count: count) }
        return (0..<count).map { index in
            let place = Float(index) * Float(values.count - 1) / Float(count - 1), low = Int(place)
            guard low + 1 < values.count else { return last }
            return values[low] + (values[low + 1] - values[low]) * (place - Float(low))
        }
    }
}
