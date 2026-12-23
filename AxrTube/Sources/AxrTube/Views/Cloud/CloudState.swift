import Foundation

/// Чем звук управляет облаком: голос волной расходится от середины к краям и вздувает клубы,
/// удары зажигают молнию внутри, долгая речь подводит зрителя ближе.
struct CloudState {
    /// Столько мгновений громкости лежит от середины облака до края.
    static let slotCount = 64
    private static let slotStep = 1.0 / 75

    /// Громкость от свежей к старой: свежая в середине, старая у краёв.
    private(set) var voice = [Float](repeating: 0, count: slotCount)
    /// Доля мгновения до следующего сдвига: без неё волна шла бы ступеньками.
    private(set) var shift: Float = 0
    /// Сколько голоса было за последнюю секунду: в долгой тишине облако меркнет и отдаляется.
    private(set) var energy: Float = 0
    /// Молния внутри облака и её номер: каждая бьёт в новом месте.
    private(set) var flash: Float = 0
    private(set) var strike = 0
    /// Ход клубов. Голос гонит их быстрее, в тишине они почти стоят.
    private(set) var drift = 0.0
    private var smooth: Float = 0
    private var sinceSlot = 0.0
    private var isStruck = false

    mutating func advance(_ fog: FogState) {
        let step = fog.step, sound = fog.level * fog.presence, hit = fog.hit * fog.presence
        // Слог не должен дёргать облако: оно тяжелее голоса и отвечает мягко.
        smooth += (sound - smooth) * Self.share(step, sound > smooth ? 0.04 : 0.14)
        energy += (sound - energy) * Self.share(step, sound > energy ? 0.7 : 1.6)
        // Место меняется только пока прежняя вспышка погасла: иначе свет перепрыгивал бы на глазах.
        if hit > 0.05, !isStruck, flash < 0.15 { strike += 1 }
        isStruck = hit > 0.05
        flash += (hit - flash) * Self.share(step, hit > flash ? 0.025 : 0.3)
        drift += step * (0.25 + 1.1 * Double(energy)) * Double(max(fog.presence, 0.2))
        sinceSlot += step
        while sinceSlot >= Self.slotStep {
            sinceSlot -= Self.slotStep
            voice.removeLast()
            voice.insert(smooth, at: 0)
        }
        shift = Float(sinceSlot / Self.slotStep)
    }

    private static func share(_ step: Double, _ settle: Double) -> Float { Float(1 - exp(-step / settle)) }
}
