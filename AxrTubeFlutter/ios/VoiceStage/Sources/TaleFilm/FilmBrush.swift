import CoreGraphics
import CoreText
import Foundation

/// Рисует кадр: лента текста едет вверх, курсор переходит со слова на слово, свет дышит вместе с голосом.
final class FilmBrush {
    private static let colors = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let green = color(0.31, 1, 0.58), night = color(0.02, 0.05, 0.04), ink = color(0.01, 0.10, 0.05)

    private static func color(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> CGColor {
        CGColor(colorSpace: colors, components: [red, green, blue, alpha])!
    }

    private let layout: FilmLayout
    private let glow: CGImage, shade: CGImage
    private var scroll: Double?
    private var cursor: (line: Int, rect: CGRect)?
    private var light = 0.0

    init(_ layout: FilmLayout) {
        self.layout = layout
        let side = FilmLook.side, whole = Double(side)
        glow = Self.image { canvas in
            let gradient = CGGradient(colorsSpace: Self.colors, colors: [Self.color(0.10, 0.62, 0.36), Self.color(0.10, 0.62, 0.36, 0)] as CFArray, locations: [0, 1])!
            let center = CGPoint(x: whole / 2, y: whole - FilmLook.eye)
            canvas.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: whole * 0.62, options: [])
        }
        // Строки у краёв растворяются.
        shade = Self.image { canvas in
            let gradient = CGGradient(colorsSpace: Self.colors, colors: [Self.night, Self.night.copy(alpha: 0)!] as CFArray, locations: [0.15, 1])!
            for (from, to) in [(whole, whole - FilmLook.fade), (0, FilmLook.fade)] {
                canvas.drawLinearGradient(gradient, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: .drawsBeforeStartLocation)
            }
        }
    }

    private static func image(_ draw: (CGContext) -> Void) -> CGImage {
        let canvas = context(nil, 0)!
        draw(canvas)
        return canvas.makeImage()!
    }

    static func context(_ memory: UnsafeMutableRawPointer?, _ row: Int) -> CGContext? {
        CGContext(
            data: memory, width: FilmLook.side, height: FilmLook.side, bitsPerComponent: 8, bytesPerRow: row, space: colors,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
    }

    /// Сдвигает ленту, курсор и свет на один кадр. Кадры идут по порядку: движение считается от прошлого.
    func move(time: Double, loudness: Double) {
        let step = 1 / Double(FilmLook.fps), place = layout.places[max(layout.word(at: time), 0)]
        light += (min(1, loudness * 5) - light) * 0.18
        let goal = place.rect.midY - FilmLook.eye, start = scroll ?? goal
        scroll = start + (goal - start) * (1 - exp(-step * 5))
        follow(place, step)
    }

    func draw(_ canvas: CGContext, time: Double, loudness: Double, part: Double) {
        move(time: time, loudness: loudness)
        let whole = Double(FilmLook.side), square = CGRect(x: 0, y: 0, width: whole, height: whole)
        canvas.setFillColor(Self.night)
        canvas.fill(square)
        canvas.setAlpha(0.35 + 0.5 * light)
        canvas.draw(glow, in: square)
        canvas.setAlpha(1)

        let now = layout.word(at: time), top = scroll ?? 0
        if now >= 0, let cursor {
            let box = cursor.rect.offsetBy(dx: 0, dy: -top).insetBy(dx: -FilmLook.halo, dy: 6)
            canvas.setFillColor(Self.green)
            canvas.addPath(CGPath(roundedRect: flip(box), cornerWidth: 20, cornerHeight: 20, transform: nil))
            canvas.fillPath()
        }
        for (index, word) in layout.places.enumerated() where word.rect.maxY > top - 20 && word.rect.minY < top + whole + 20 {
            let tone = index == now ? Self.ink : Self.color(1, 1, 1, index < now ? 0.94 : 0.4)
            canvas.setFillColor(tone)
            canvas.textPosition = CGPoint(x: word.rect.minX, y: whole - (word.rect.minY - top + FilmLook.line * 0.73))
            CTLineDraw(word.glyphs, canvas)
        }
        canvas.draw(shade, in: square)
        canvas.setFillColor(Self.color(1, 1, 1, 0.16))
        canvas.fill(CGRect(x: 0, y: 0, width: whole, height: 8))
        canvas.setFillColor(Self.green)
        canvas.fill(CGRect(x: 0, y: 0, width: whole * part, height: 8))
        sign(canvas)
    }

    /// По строке курсор скользит, а на новую строку переходит сразу: иначе он летел бы поперёк текста.
    private func follow(_ place: FilmLayout.Place, _ step: Double) {
        guard let old = cursor, old.line == place.line else { return cursor = (place.line, place.rect) }
        let share = 1 - exp(-step * 24), to = place.rect
        cursor = (place.line, CGRect(
            x: old.rect.minX + (to.minX - old.rect.minX) * share, y: to.minY,
            width: old.rect.width + (to.width - old.rect.width) * share, height: to.height
        ))
    }

    private func flip(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: Double(FilmLook.side) - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Знак AXR в углу: экран с усиками. Лист 32 на 27, как в `axr_mark.dart`.
    private func sign(_ canvas: CGContext) {
        let zoom = 2.4
        canvas.saveGState()
        canvas.translateBy(x: Double(FilmLook.side) - 32 * zoom - 34, y: Double(FilmLook.side) - 30)
        canvas.scaleBy(x: zoom, y: -zoom)
        canvas.setStrokeColor(Self.green.copy(alpha: 0.85)!)
        canvas.setLineWidth(1.9)
        canvas.setLineCap(.round)
        canvas.setLineJoin(.round)
        let letters: [[(Double, Double)]] = [
            [(16, 8), (9.6, 1.9)], [(16, 8), (22.4, 1.9)],
            [(4.9, 21.4), (7.8, 12.4), (10.7, 21.4)], [(6, 18.6), (9.6, 18.6)], [(13.5, 12.4), (18.7, 21.4)], [(18.7, 12.4), (13.5, 21.4)],
            [(21.6, 21.4), (21.6, 12.4), (24.6, 12.4), (26.6, 13.6), (26.6, 16.3), (24.6, 17.5), (21.6, 17.5)], [(24.2, 17.5), (27, 21.4)],
        ]
        for stroke in letters { canvas.addLines(between: stroke.map { CGPoint(x: $0.0, y: $0.1) }) }
        canvas.addPath(CGPath(roundedRect: CGRect(x: 1.2, y: 8, width: 29.6, height: 17.8), cornerWidth: 4.6, cornerHeight: 4.6, transform: nil))
        canvas.strokePath()
        canvas.restoreGState()
    }
}
