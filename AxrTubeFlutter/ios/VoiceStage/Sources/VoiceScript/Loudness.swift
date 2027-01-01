/// Делает все фразы одинаково громкими на слух. По одному только пику они расходились на 5–11 дБ: резкий звук
/// в начале — и вся фраза выходила тихой. Тот же расчёт в `Loudness.kt`.
enum Loudness {
    /// Средняя громкость речи без пауз и самый высокий пик.
    static let goal: Float = 0.14, top: Float = 0.9

    /// Пауза — то, что тише самого громкого места на 30 дБ.
    static func of(_ sound: [Float], rate: Int) -> Float {
        let size = max(1, rate * 30 / 1000), count = max(1, sound.count / size)
        let powers = (0..<count).map { place in
            let part = sound[(place * size)..<min(sound.count, (place + 1) * size)]
            return part.reduce(0) { $0 + $1 * $1 } / Float(max(1, part.count))
        }
        let quiet = (powers.max() ?? 0) * 0.001, speech = powers.filter { $0 > quiet }
        return speech.isEmpty ? 0 : (speech.reduce(0, +) / Float(speech.count)).squareRoot()
    }

    static func level(_ sound: [Float], rate: Int) -> [Float] {
        let peak = sound.reduce(0) { max($0, abs($1)) }, loud = of(sound, rate: rate)
        guard peak > 0, loud > 0 else { return sound }
        // Пики прижимаем не больше чем вдвое: сильнее уже слышно.
        let most = 2 * top / peak
        var gain = min(goal / loud, most), result = press(sound, gain, rate)
        for _ in 0..<2 {
            let miss = goal / of(result, rate: rate)
            guard miss > 1.03, gain < most else { break }
            gain = min(gain * miss, most)
            result = press(sound, gain, rate)
        }
        return result
    }

    /// Усиливает, а вокруг пиков плавно, за 10–20 мс, убавляет.
    private static func press(_ sound: [Float], _ gain: Float, _ rate: Int) -> [Float] {
        let size = max(1, rate / 200), count = (sound.count + size - 1) / size
        let need = (0..<count).map { place in
            let peak = sound[(place * size)..<min(sound.count, (place + 1) * size)].reduce(0) { max($0, abs($1)) } * gain
            return peak > top ? top / peak : 1
        }
        let low = (0..<count).map { need[max(0, $0 - 3)...min(count - 1, $0 + 3)].min() ?? 1 }
        let soft = (0..<count).map { place in (-2...2).reduce(Float(0)) { $0 + low[min(max(place + $1, 0), count - 1)] } / 5 }
        return sound.indices.map { index in
            let place = max(0, (Float(index) + 0.5) / Float(size) - 0.5), from = min(Int(place), count - 1)
            let next = soft[min(from + 1, count - 1)], part = place - Float(from)
            return sound[index] * gain * (soft[from] + (next - soft[from]) * part)
        }
    }
}
