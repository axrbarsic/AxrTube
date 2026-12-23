import Foundation

/// Память живых картинок: что звучало только что, сколько голоса было за секунду и куда всё успело уплыть.
struct GlowState {
    /// Столько мгновений громкости помнит картинка, это около полутора секунд.
    static let slotCount = 96
    private static let slotStep = 1.0 / 64
    /// Столько хребтов видно до горизонта.
    static let ridgeCount = 14
    /// Через столько секунд рождается новый хребет.
    private static let ridgeStep = 0.26

    /// Громкость от свежей к старой.
    private(set) var voice = [Float](repeating: 0, count: slotCount)
    /// Доля мгновения до следующего сдвига: без неё движение шло бы ступеньками.
    private(set) var shift: Float = 0
    /// Сколько голоса было за последнюю секунду.
    private(set) var energy: Float = 0
    /// Вспышка от удара и её номер: каждая загорается в новом месте.
    private(set) var flash: Float = 0
    private(set) var strike = 0
    /// Ход дымки: голос гонит её быстрее, в тишине она почти стоит.
    private(set) var drift = 0.0
    /// Высота хребтов от ближнего, живого, к дальним.
    private(set) var ridges = [Float](repeating: 0, count: ridgeCount)
    /// Сколько хребтов уже родилось, с долей следующего.
    private(set) var born = 0.0
    private var smooth: Float = 0
    private var sinceSlot = 0.0
    private var isStruck = false

    mutating func advance(_ fog: FogState) {
        let step = fog.step, sound = fog.level * fog.presence, hit = fog.hit * fog.presence
        smooth += (sound - smooth) * Self.share(step, sound > smooth ? 0.03 : 0.12)
        energy += (sound - energy) * Self.share(step, sound > energy ? 0.5 : 1.4)
        // Место меняется только пока прежняя вспышка погасла: иначе свет перепрыгивал бы на глазах.
        if hit > 0.05, !isStruck, flash < 0.15 { strike += 1 }
        isStruck = hit > 0.05
        flash += (hit - flash) * Self.share(step, hit > flash ? 0.025 : 0.3)
        drift += step * (0.25 + 0.9 * Double(energy)) * Double(max(fog.presence, 0.2))

        sinceSlot += step
        while sinceSlot >= Self.slotStep {
            sinceSlot -= Self.slotStep
            voice.removeLast()
            voice.insert(smooth, at: 0)
        }
        shift = Float(sinceSlot / Self.slotStep)

        let before = Int(born)
        born += step / Self.ridgeStep * Double(fog.presence)
        if Int(born) > before {
            ridges.removeLast()
            ridges.insert(0, at: 0)
        }
        // Ближний хребет растёт вместе со словом и запоминает его самое громкое место.
        ridges[0] = max(ridges[0], smooth)
    }

    private static func share(_ step: Double, _ settle: Double) -> Float { Float(1 - exp(-step / settle)) }
}
