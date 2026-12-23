import Foundation

/// Что знают «Волны 3D»: какие частоты звучали только что и сколько волн уже пролетело навстречу.
struct WavesState {
    static let bandCount = 24
    /// Столько мгновений помнят волны, это 1,7 секунды: за них звук доходит до горизонта.
    static let slotCount = 40
    private static let slotStep = 1.0 / 24
    /// Тише самой громкой полосы на столько — уже ровная вода.
    private static let depth: Float = 0.5

    /// Подряд: полосы нынешнего мгновения, затем всё более давних.
    private(set) var history = [Float](repeating: 0, count: bandCount * slotCount)
    /// Доля мгновения до следующего сдвига: без неё волна шла бы ступеньками.
    private(set) var shift: Float = 0
    /// Сколько волн пролетело, с долей. Голос прибавляет скорости.
    private(set) var flight = 0.0
    /// Сколько голоса было за последнюю секунду.
    private(set) var energy: Float = 0
    private(set) var flash: Float = 0
    private(set) var path = FlightPath()
    private var live = [Float](repeating: 0, count: bandCount)
    private var loudest: Float = 0.6
    private var sinceSlot = 0.0

    mutating func advance(_ fog: FogState) {
        let step = fog.step, sound = fog.level * fog.presence, hit = fog.hit * fog.presence
        energy += (sound - energy) * Self.share(step, sound > energy ? 0.5 : 1.4)
        flash += (hit - flash) * Self.share(step, hit > flash ? 0.03 : 0.3)
        flight += step * (1.1 + 2.6 * Double(energy) + 1.2 * Double(flash)) * Double(fog.presence)
        path.advance(by: step * Double(fog.presence), energy: energy)
        hear(fog, step)

        sinceSlot += step
        while sinceSlot >= Self.slotStep {
            sinceSlot -= Self.slotStep
            history.removeLast(Self.bandCount)
            history.insert(contentsOf: live, at: 0)
        }
        history.replaceSubrange(0..<Self.bandCount, with: live)
        shift = Float(sinceSlot / Self.slotStep)
    }

    /// Уровень подстраивается под ролик: тихая запись поднимает волны так же высоко, как громкая.
    private mutating func hear(_ fog: FogState, _ step: Double) {
        let bands = fog.bands.isEmpty ? live.map { _ in Float.zero } : FogState.resample(fog.bands, to: Self.bandCount)
        let peak = max(bands.max() ?? 0, 0.5)
        if !fog.bands.isEmpty { loudest += (peak - loudest) * Self.share(step, peak > loudest ? 0.12 : 4) }
        for index in live.indices {
            let part = min(max((bands[index] - loudest + Self.depth) / Self.depth, 0), 1.1)
            let goal = pow(part, 1.5) * (0.1 + 0.9 * fog.level) * fog.presence
            live[index] += (goal - live[index]) * Self.share(step, goal > live[index] ? 0.03 : 0.16)
        }
    }

    private static func share(_ step: Double, _ settle: Double) -> Float { Float(1 - exp(-step / settle)) }
}
