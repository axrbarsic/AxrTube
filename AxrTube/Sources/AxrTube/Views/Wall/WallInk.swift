import CoreGraphics
import CoreText
import Foundation
import SwiftUI

/// Слова одного экрана «Монолита», набранные на общей картинке с запасом чёткости: на экране они растут и сжимаются.
struct WallInk: Sendable {
    /// Рамка слова в долях размера букв: выше базовой линии и ниже неё.
    static let above: CGFloat = 0.96, below: CGFloat = 0.28
    /// Поле вокруг слова, чтобы соседи по картинке не просвечивали.
    private static let gap = 6
    private static let widest = 2048, reserve: CGFloat = 1.2

    /// Место каждого слова на картинке в долях её размера.
    let places: [SIMD4<Float>]
    let pixels: [UInt8]
    let width: Int, height: Int

    init?(_ page: WallPlan.Page, of plan: WallPlan, scale: CGFloat) {
        var drawn: [(text: CTLine, spot: CGRect, size: CGFloat)] = [], x = Self.gap, top = Self.gap, tallest = 0
        for row in page.rows {
            for word in plan.words[row.words] {
                let room = CGFloat(Self.widest - Self.gap * 2) / word.width
                let size = min(row.fontSize * scale * Self.reserve, room)
                let wide = Int((word.width * size).rounded(.up)), tall = Int((size * (Self.above + Self.below)).rounded(.up))
                if x + wide + Self.gap > Self.widest { (x, top, tallest) = (Self.gap, top + tallest + Self.gap, 0) }
                drawn.append((Self.typeset(word.text, size), CGRect(x: x, y: top, width: wide, height: tall), size))
                x += wide + Self.gap
                tallest = max(tallest, tall)
            }
        }
        let height = top + tallest + Self.gap
        // Шире этого картинку видеочип не примет.
        guard !drawn.isEmpty, height <= 8192, let canvas = CGContext(
            data: nil, width: Self.widest, height: height, bitsPerComponent: 8, bytesPerRow: Self.widest,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        canvas.setFillColor(gray: 1, alpha: 1)
        for item in drawn {
            canvas.textPosition = CGPoint(x: item.spot.minX, y: CGFloat(height) - item.spot.minY - item.size * Self.above)
            CTLineDraw(item.text, canvas)
        }
        guard let data = canvas.data else { return nil }
        pixels = Array(UnsafeRawBufferPointer(start: data, count: Self.widest * height))
        (width, self.height) = (Self.widest, height)
        places = drawn.map { SIMD4(Float($0.spot.minX) / Float(Self.widest), Float($0.spot.minY) / Float(height),
                                   Float($0.spot.width) / Float(Self.widest), Float($0.spot.height) / Float(height)) }
    }

    /// Ширина слова при размере букв в одну точку.
    static func width(of text: String) -> CGFloat { CTLineGetTypographicBounds(typeset(text, 40), nil, nil, nil) / 40 }

    // MARK: Шрифт

    #if os(macOS)
    private typealias PlatformFont = NSFont
    #else
    private typealias PlatformFont = UIFont
    #endif

    private static func font(_ size: CGFloat) -> CTFont {
        let plain = PlatformFont.systemFont(ofSize: size, weight: .bold)
        guard let round = plain.fontDescriptor.withDesign(.rounded) else { return plain as CTFont }
        let font: PlatformFont? = PlatformFont(descriptor: round, size: size)
        return (font ?? plain) as CTFont
    }

    private static func typeset(_ text: String, _ size: CGFloat) -> CTLine {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        let white = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [key: font(size), white: true]))
    }
}
