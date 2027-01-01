/// Что делают с готовым звуком фразы.
public extension Script {
    /// Паузы внутри фразы, миллисекунды: начало и конец, подряд. По ним узнаём, где в звуке какое слово.
    static func gaps(_ sound: [Int16], rate: Int) -> [Int] {
        let step = rate / 100, quiet = 0.02 * Double(Int16.max), least = 9
        guard step > 0 else { return [] }
        let isQuiet = stride(from: 0, to: sound.count - step + 1, by: step).map { from in
            (sound[from..<(from + step)].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(step)).squareRoot() <= quiet
        }
        var result: [Int] = [], start: Int?
        for (place, isStill) in isQuiet.enumerated() {
            if isStill { start = start ?? place } else {
                // Тишина до первого слова — не пауза.
                if let from = start, from > 0, place - from >= least { result += [from * 10, place * 10] }
                start = nil
            }
        }
        return result
    }

    /// Тишина по краям мешает уложиться в реплику; громкость у всех фраз одна.
    static func trim(_ sound: UnsafeBufferPointer<Float>, rate: Int) -> [Int16] {
        let silence: Float = 0.01
        guard let first = sound.firstIndex(where: { abs($0) > silence }), let last = sound.lastIndex(where: { abs($0) > silence }) else { return [] }
        let speech = Array(sound[max(0, first - rate / 50)..<min(sound.count, last + rate / 20)])
        return Loudness.level(speech, rate: rate).map { Int16(max(-1, min(1, $0)) * Float(Int16.max)) }
    }
}
