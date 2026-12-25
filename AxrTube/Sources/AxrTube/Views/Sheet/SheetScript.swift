import CoreGraphics
import AxrTubeCore

/// Что бежит по полотну: стенограмма ролика или код приложения.
protocol SheetScript: Sendable {
    var count: Int { get }
    /// Тот же ли это текст: у нового полотно перебирается сразу.
    func isSame(as other: any SheetScript) -> Bool
    func page(around line: Int, width: CGFloat, scale: CGFloat, style: SheetStyle) -> SheetPage?
}

extension SpokenTranscript: SheetScript {
    var count: Int { lines.count }
    func isSame(as other: any SheetScript) -> Bool { (other as? Self) == self }
    func page(around line: Int, width: CGFloat, scale: CGFloat, style: SheetStyle) -> SheetPage? {
        SheetPage(self, around: line, width: width, scale: scale, style: style)
    }
}

extension CodeTape: SheetScript {
    var count: Int { lines.count }
    /// Лента только удлиняется: набранное остаётся верным.
    func isSame(as other: any SheetScript) -> Bool { other is Self }
    func page(around line: Int, width: CGFloat, scale: CGFloat, style: SheetStyle) -> SheetPage? {
        SheetPage(code: lines, around: line, width: width, scale: scale, style: style)
    }
}
