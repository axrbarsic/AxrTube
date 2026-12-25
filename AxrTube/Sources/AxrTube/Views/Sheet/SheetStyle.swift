import CoreGraphics

/// Размеры полотна: полоса под плеером или весь экран.
struct SheetStyle: Equatable, Sendable {
    let fontSize: CGFloat
    /// Узлов резины поперёк и вдоль.
    let columns: Int, rows: Int
    /// Сколько фраз набрано после звучащей.
    let after: Int
    /// Точек дыма на точку экрана: он размыт, на весь экран хватает меньшего.
    let air: Float
    /// Во сколько раз клубы крупнее: на большом экране мелкие слились бы в рябь.
    let plume: Float
    /// Сколько строк лежит до звучащей и как близко к краю куска она может подойти.
    var before = 5, reserve = 3
    /// Сила толчка от нового слова: код читается втрое быстрее речи.
    var knock: Float = 1
    var isCode = false

    static let strip = SheetStyle(fontSize: 25, columns: 27, rows: 19, after: 8, air: 1, plume: 1)
    static let stage = SheetStyle(fontSize: 35, columns: 27, rows: 45, after: 11, air: 0.6, plume: 2.6)

    static let codeStrip = SheetStyle(fontSize: 14, columns: 27, rows: 19, after: 22, air: 1, plume: 1, before: 12, reserve: 9, knock: 0.3, isCode: true)
    static let codeStage = SheetStyle(fontSize: 16, columns: 27, rows: 45, after: 44, air: 0.6, plume: 2.6, before: 34, reserve: 24, knock: 0.3, isCode: true)

    var rowHeight: CGFloat { (fontSize * 1.48).rounded() }
    var lineGap: CGFloat { isCode ? 0 : (fontSize * 0.36).rounded() }
}
