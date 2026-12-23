/// Характер роя: из каких фигур он выбирает, как часто их меняет и насколько резко летают частицы.
struct SwarmTemper: Sendable {
    let kinds: [SwarmFigure.Kind], companions: [SwarmFigure.Kind]
    /// Сколько секунд живёт фигура и сколько её нельзя сменить даже громким ударом.
    var length: ClosedRange<Double>, shortest: Double
    /// С какой силы звук считается ударом, как часто удары возможны и какая их доля меняет фигуру.
    let threshold: Float, shockRest: Double, changes: Double
    /// Какая доля смен оставляет тот же вид фигуры и меняет только её числа.
    let mutates: Double
    /// Отдых между кувырками и их длительность по сравнению с «Роем».
    let flipRest: Double, flips: Double, haste: Double
    /// Размеры главной фигуры и спутницы, как часто спутница заметна и сколько частиц ей достаётся.
    let main: Float, side: Float, pairs: Float, share: ClosedRange<Float>
    /// Держать фигуры вдоль экрана, чтобы он всегда был занят от края до края.
    let isWide: Bool
    /// Во сколько раз быстрее течёт время внутри фигур: в тишине и на громком звуке.
    let rush: ClosedRange<Double>
    let spread: ClosedRange<Float>, stiffness: ClosedRange<Float>, damping: ClosedRange<Float>, swell: ClosedRange<Float>

    /// «Рой»: частицы колышутся и подолгу собираются.
    static let flow = Self(kinds: SwarmFigure.Kind.flowing, companions: SwarmFigure.Kind.companions, length: 4.2...8.5, shortest: 2.8,
                           threshold: 0.34, shockRest: 0.28, changes: 0.3, mutates: 0, flipRest: 2, flips: 0.55, haste: 1,
                           main: 1, side: 1.45, pairs: 0.6, share: 0.12...0.34, isWide: false, rush: 1...1,
                           spread: 0.3...1.5, stiffness: 16...46, damping: 0.38...0.85, swell: 0.25...0.6)
    /// «Импульс»: всё занято от края до края, фигуры, массы и россыпи точек сменяют друг друга по нескольку раз в секунду.
    /// `stiffness` здесь — быстрота полёта, `damping` — изгиб пути.
    static let pulse = Self(kinds: SwarmFigure.Kind.solid + SwarmFigure.Kind.space, companions: SwarmFigure.Kind.space, length: 0.24...0.75,
                            shortest: 0.13, threshold: 0.1, shockRest: 0.1, changes: 0.85, mutates: 0.35, flipRest: 0.7, flips: 0.25, haste: 0.42,
                            main: 1.3, side: 1, pairs: 1, share: 0.25...0.5, isWide: true, rush: 2.5...8,
                            spread: 0...0.04, stiffness: 42...70, damping: 0.2...0.8, swell: 0.4...0.8)
}
