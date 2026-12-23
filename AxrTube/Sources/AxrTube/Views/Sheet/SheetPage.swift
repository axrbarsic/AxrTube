import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import AxrTubeCore

/// Кусок стенограммы, набранный на одной картинке: несколько фраз до звучащей и после неё.
/// Перебирается, только когда звучащая фраза подходит к краю куска.
struct SheetPage: Sendable {
    /// Сколько фраз лежит вокруг звучащей и как близко к краю она может подойти.
    static let before = 5, after = 8, reserve = 3
    static let fontSize: CGFloat = 25, rowHeight: CGFloat = 37, lineGap: CGFloat = 9, margin: CGFloat = 18

    let lines: Range<Int>
    let size: CGSize
    /// Место каждого слова: по фразам, начиная с `lines.lowerBound`.
    let words: [[CGRect]]
    /// Непрозрачность букв, один байт на точку, строки сверху вниз.
    let pixels: [UInt8]
    let pixelWidth: Int, pixelHeight: Int

    init?(_ transcript: SpokenTranscript, around line: Int, width: CGFloat, scale: CGFloat) {
        let lines = max(0, line - Self.before)..<min(transcript.lines.count, line + Self.after + 1)
        guard transcript.lines.indices.contains(line), width > Self.margin * 4, scale > 0 else { return nil }
        let font = Self.font
        let space = Self.width(of: Self.typeset(" ", font))
        var placed: [[CGRect]] = [], drawn: [(CTLine, CGPoint)] = [], top: CGFloat = 0
        for spoken in transcript.lines[lines] {
            var x = Self.margin, rects: [CGRect] = []
            for word in spoken.words {
                let text = Self.typeset(word.text, font), length = Self.width(of: text)
                if x > Self.margin, x + length > width - Self.margin { (x, top) = (Self.margin, top + Self.rowHeight) }
                rects.append(CGRect(x: x, y: top, width: length, height: Self.rowHeight))
                drawn.append((text, CGPoint(x: x, y: top + Self.rowHeight * 0.72)))
                x += length + space
            }
            placed.append(rects)
            top += Self.rowHeight + Self.lineGap
        }
        let size = CGSize(width: width, height: top)
        (pixelWidth, pixelHeight) = (Int(width * scale), Int(top * scale))
        guard pixelWidth > 0, pixelHeight > 0, let canvas = CGContext(
            data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: pixelWidth,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        canvas.scaleBy(x: scale, y: scale)
        canvas.setFillColor(gray: 1, alpha: 1)
        for (text, spot) in drawn {
            canvas.textPosition = CGPoint(x: spot.x, y: top - spot.y)
            CTLineDraw(text, canvas)
        }
        guard let data = canvas.data else { return nil }
        pixels = Array(UnsafeRawBufferPointer(start: data, count: pixelWidth * pixelHeight))
        (self.lines, self.size, words) = (lines, size, placed)
    }

    /// Хватит ли этого куска, когда звучит фраза `line`.
    func covers(_ line: Int, of count: Int) -> Bool {
        lines.contains(line) && (lines.lowerBound == 0 || line - lines.lowerBound >= Self.reserve)
            && (lines.upperBound == count || lines.upperBound - 1 - line >= Self.reserve)
    }

    func place(line: Int, word: Int) -> CGRect? {
        guard lines.contains(line) else { return nil }
        let rects = words[line - lines.lowerBound]
        return rects.indices.contains(word) ? rects[word] : nil
    }

    func line(at y: CGFloat) -> Int? {
        words.firstIndex { row in row.last.map { y < $0.maxY + Self.lineGap / 2 } ?? false }.map { $0 + lines.lowerBound }
    }

    // MARK: Шрифт

    #if os(macOS)
    private typealias PlatformFont = NSFont
    #else
    private typealias PlatformFont = UIFont
    #endif

    private static var font: CTFont {
        let plain = PlatformFont.systemFont(ofSize: fontSize, weight: .semibold)
        guard let round = plain.fontDescriptor.withDesign(.rounded) else { return plain as CTFont }
        let font: PlatformFont? = PlatformFont(descriptor: round, size: fontSize)
        return (font ?? plain) as CTFont
    }

    private static func typeset(_ text: String, _ font: CTFont) -> CTLine {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        let white = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [key: font, white: true]))
    }

    private static func width(of line: CTLine) -> CGFloat { CTLineGetTypographicBounds(line, nil, nil, nil) }
}
