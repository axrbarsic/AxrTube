import CoreGraphics
import CoreText
import SwiftUI
import AxrTubeCore

/// Кусок кода, набранный для полотна: рядом с непрозрачностью букв лежит номер краски.
extension SheetPage {
    init?(code: [CodeLine], around line: Int, width: CGFloat, scale: CGFloat, style: SheetStyle) {
        let lines = max(0, line - style.before)..<min(code.count, line + style.after + 1)
        guard code.indices.contains(line), width > Self.margin * 4, scale > 0 else { return nil }
        let normal = Self.monospaced(style.fontSize, .medium), bold = Self.monospaced(style.fontSize, .bold)
        // Все знаки одной ширины: место слова считается без измерений.
        let letter = CTLineGetTypographicBounds(Self.typeset("0", normal), nil, nil, nil)
        let room = Int((width - Self.margin * 2) / letter)
        guard room > 12 else { return nil }
        var placed: [[CGRect]] = [], drawn: [(run: CodeWord.Run, x: CGFloat, y: CGFloat)] = [], top: CGFloat = 0
        for words in code[lines].map(\.words) {
            // Глубокий отступ съел бы половину узкого экрана.
            let indent = min((words.first?.gap ?? 0) / 2, 10)
            var at = indent, rects: [CGRect] = []
            for (index, word) in words.enumerated() {
                if index > 0 { at += min(word.gap, 1) }
                if at > indent, at + word.length > room { (at, top) = (indent + 2, top + style.rowHeight) }
                let x = Self.margin + CGFloat(at) * letter
                rects.append(CGRect(x: x, y: top, width: CGFloat(word.length) * letter, height: style.rowHeight))
                var from = x
                for run in word.runs {
                    drawn.append((run, from, top))
                    from += CGFloat(run.text.count) * letter
                }
                at += word.length
            }
            placed.append(rects)
            top += style.rowHeight + style.lineGap
        }
        let size = CGSize(width: width, height: top)
        let ink = Self.canvas(size, scale: scale) { canvas in
            canvas.setFillColor(gray: 1, alpha: 1)
            for (run, x, y) in drawn {
                canvas.textPosition = CGPoint(x: x, y: top - y - style.rowHeight * 0.72)
                CTLineDraw(Self.typeset(run.text, run.ink == .keyword ? bold : normal), canvas)
            }
        }
        let paint = Self.canvas(size, scale: scale) { canvas in
            canvas.setShouldAntialias(false)
            for (run, x, y) in drawn {
                canvas.setFillColor(gray: CGFloat(run.ink.rawValue) / 8, alpha: 1)
                canvas.fill(CGRect(x: x, y: top - y - style.rowHeight, width: CGFloat(run.text.count) * letter, height: style.rowHeight))
            }
        }
        guard let ink, let paint, ink.pixels.count == paint.pixels.count else { return nil }
        let both = [UInt8](unsafeUninitializedCapacity: ink.pixels.count * 2) { buffer, count in
            for index in ink.pixels.indices { (buffer[index * 2], buffer[index * 2 + 1]) = (ink.pixels[index], paint.pixels[index]) }
            count = ink.pixels.count * 2
        }
        self.init(style: style, lines: lines, size: size, words: placed, pixels: both, channels: 2, pixelWidth: ink.width, pixelHeight: ink.height)
    }
}
