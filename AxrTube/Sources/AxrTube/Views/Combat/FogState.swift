import Foundation

/// Что туман слышит: громкость сейчас, удары, форму луча и как быстро он движется.
struct FogState {
    static let waveCount = 128, trailCount = 6
    /// Через столько секунд луч оставляет новый отпечаток.
    private static let trailStep = 0.045
    /// Столько последних столбиков громкости — это «сейчас», около 0,1 с.
    private static let recentBars = 3

    /// Подряд: нынешний луч, затем отпечатки от свежего к старому.
    private(set) var waves = [Float](repeating: 0, count: waveCount * trailCount)
    /// На сколько сдвинулась каждая точка луча за этот кадр: так он толкает дым.
    private(set) var pushes = [Float](repeating: 0, count: waveCount)
    /// Громкость прямо сейчас, 0…1.
    private(set) var level: Float = 0
    /// Удар: насколько звук громче, чем был только что.
    private(set) var hit: Float = 0
    /// Скорость изменения громкости: плюс раздувает облако, минус сжимает.
    private(set) var surge: Float = 0
    private(set) var presence: Float = 0
    private(set) var time = 0.0
    /// Длина этого кадра для симуляции.
    private(set) var step = 0.0
    /// Полосы частот от басов к шипящим. Пусто, когда ничего не звучит.
    private(set) var bands: [Float] = []
    private var usual: Float = 0
    private var sincePrint = 0.0

    /// Громче или тише обычного: этим дышит полотно стенограммы.
    var swing: Float { level - usual }

    /// Рассеялся до конца: рисовать больше нечего.
    var isSettled: Bool { presence < 0.004 }

    /// - Parameter calm: «Уменьшение движения»: толчки почти не видны.
    mutating func advance(by elapsed: Double, bars: [Float], wave: [Float], bands: [Float] = [], isPlaying: Bool, calm: Bool) {
        let elapsed = min(max(elapsed, 0), 0.05), force: Float = calm ? 0.2 : 1
        step = elapsed * (calm ? 0.4 : 1)
        time += step
        let heard = isPlaying && !bars.isEmpty
        self.bands = heard ? bands : []
        presence += ((heard ? 1 : 0) - presence) * Self.share(elapsed, heard ? 0.35 : 0.9)

        let recent = bars.suffix(Self.recentBars)
        let loud = heard ? min(max(recent.reduce(0, +) / Float(max(recent.count, 1)), 0), 1) : 0
        let before = level
        level += (loud - level) * Self.share(elapsed, loud > level ? 0.025 : 0.11)
        surge = elapsed > 0 ? min(max((level - before) / Float(elapsed), -5), 9) * force : 0
        usual += (level - usual) * Self.share(elapsed, 0.35)
        hit = min(max(level - usual - 0.04, 0) * 2.2, 1) * force

        leavePrint(after: elapsed)
        let line = heard && wave.count > 1 ? Self.resample(wave, to: Self.waveCount) : [Float](repeating: 0, count: Self.waveCount)
        let follow = Self.share(elapsed, heard ? 0.022 : 0.25)
        for index in line.indices {
            let shift = (min(max(line[index], -1), 1) - waves[index]) * follow
            waves[index] += shift
            pushes[index] = heard ? shift * force : 0
        }
    }

    private mutating func leavePrint(after elapsed: Double) {
        sincePrint += elapsed
        guard sincePrint >= Self.trailStep else { return }
        sincePrint = 0
        waves.replaceSubrange(Self.waveCount..., with: Array(waves[..<(waves.count - Self.waveCount)]))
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
