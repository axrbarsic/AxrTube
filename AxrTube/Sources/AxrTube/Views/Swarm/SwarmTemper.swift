/// Характер роя: из каких фигур он выбирает, как часто их меняет и насколько резко летают частицы.
struct SwarmTemper: Sendable {
    let kinds: [SwarmFigure.Kind], companions: [SwarmFigure.Kind]
    /// Сколько секунд живёт фигура и сколько её нельзя сменить даже громким ударом.
    let length: ClosedRange<Double>, shortest: Double
    /// С какой силы звук считается ударом, как часто удары возможны и какая их доля меняет фигуру.
    let threshold: Float, shockRest: Double, changes: Double
    /// Какая доля смен оставляет тот же вид фигуры и меняет только её числа.
    let mutates: Double
    /// Отдых между кувырками и их длительность по сравнению с «Роем».
    let flipRest: Double, flips: Double, haste: Double
    /// На сколько камера стоит дальше, чем в «Рое».
    let away: Double
    let spread: ClosedRange<Float>, stiffness: ClosedRange<Float>, damping: ClosedRange<Float>, swell: ClosedRange<Float>

    /// «Рой»: частицы колышутся и подолгу собираются.
    static let flow = Self(kinds: SwarmFigure.Kind.flowing, companions: SwarmFigure.Kind.companions, length: 4.2...8.5, shortest: 2.8,
                           threshold: 0.34, shockRest: 0.28, changes: 0.3, mutates: 0, flipRest: 2, flips: 0.55, haste: 1, away: 0,
                           spread: 0.3...1.5, stiffness: 16...46, damping: 0.38...0.85, swell: 0.25...0.6)
    /// «Импульс»: фигура встаёт за доли секунды и меняется в такт речи. `stiffness` здесь — быстрота полёта, `damping` — изгиб пути.
    static let pulse = Self(kinds: SwarmFigure.Kind.solid, companions: [.rings, .comets, .mandala], length: 1.6...3.4, shortest: 0.75,
                            threshold: 0.2, shockRest: 0.2, changes: 0.6, mutates: 0.45, flipRest: 1.6, flips: 0.3, haste: 0.7, away: 0.55,
                            spread: 0.02...0.12, stiffness: 25...38, damping: 0.25...0.9, swell: 0.4...0.75)
}
