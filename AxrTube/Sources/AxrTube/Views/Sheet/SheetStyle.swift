import CoreGraphics

/// Размеры полотна: полоса под плеером или весь экран, лежит оно перед глазами или летит навстречу ковром.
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
    /// Ковёр: строки идут от горизонта к ногам, поэтому набраны снизу вверх.
    var isCarpet = false

    static let strip = SheetStyle(fontSize: 25, columns: 27, rows: 19, after: 8, air: 1, plume: 1)
    static let stage = SheetStyle(fontSize: 35, columns: 27, rows: 45, after: 11, air: 0.6, plume: 2.6)

    static let carpetStrip = SheetStyle(fontSize: 25, columns: 27, rows: 45, after: 11, air: 1, plume: 1, isCarpet: true)
    static let carpetStage = SheetStyle(fontSize: 35, columns: 27, rows: 72, after: 17, air: 1, plume: 2.2, isCarpet: true)

    /// Где от верха полотна держится звучащая строка.
    func rest(in window: CGSize) -> CGFloat {
        isCarpet ? CGFloat(CarpetView(window: SIMD2(Float(window.width), Float(window.height))).rest) : window.height * 0.54
    }

    var rowHeight: CGFloat { (fontSize * 1.48).rounded() }
    var lineGap: CGFloat { (fontSize * 0.36).rounded() }
}
