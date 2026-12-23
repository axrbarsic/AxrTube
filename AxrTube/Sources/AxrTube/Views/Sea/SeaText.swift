import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import AxrTubeCore

/// Фраза, разложенная на искры: где стоит каждая и какому слову принадлежит.
/// Ноль координат — у горизонта посередине экрана, вверх положительные, вглубь тоже.
struct SeaText: Sendable {
    /// Столько искр складывают одну фразу.
    static let sparkCount = 56_000
    static let mostWords = 48
    private static let margin: CGFloat = 22, density: CGFloat = 2

    /// Место искры и номер её слова.
    let sparks: [SIMD4<Float>]
    /// Середина каждого слова: от неё оно раздувается.
    let centers: [SIMD4<Float>]
    /// Толщина букв.
    let depth: Float

    init?(_ line: SpokenLine, scene: SeaScene) {
        let words = line.words.prefix(Self.mostWords).map(\.text)
        guard let rows = Self.fit(words, scene) else { return nil }
        let width = CGFloat(scene.window.x), height = rows.pitch * CGFloat(rows.count)
        let across = Int(width * Self.density), down = Int(height * Self.density)
        // Фраза висит над самой водой, а короткая чуть приподнята к середине неба.
        let sky = CGFloat(scene.horizon) - 14, bottom = CGFloat(-scene.deck) + 12 + max(sky - height, 0) * 0.42
        guard across > 0, down > 0, let canvas = CGContext(
            data: nil, width: across, height: down, bitsPerComponent: 8, bytesPerRow: across,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        depth = Float(rows.font * 0.24)
        // Каждое слово рисуется своим номером: по нему точка узнаёт хозяина.
        var centers: [SIMD4<Float>] = [], ink: [(x: Int, y: Int, word: Int, isEdge: Bool)] = []
        for (index, word) in rows.words.enumerated() {
            canvas.clear(CGRect(x: 0, y: 0, width: across, height: down))
            canvas.saveGState()
            canvas.scaleBy(x: Self.density, y: Self.density)
            canvas.setFillColor(gray: 1, alpha: 1)
            let base = height - CGFloat(word.row + 1) * rows.pitch + rows.pitch * 0.28
            canvas.textPosition = CGPoint(x: word.x, y: base)
            CTLineDraw(word.text, canvas)
            canvas.restoreGState()
            centers.append(SIMD4(Float(word.x + word.width / 2 - width / 2), Float(bottom + base + rows.font * 0.3), 0, 0))
            guard let data = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            let left = max(Int(word.x * Self.density) - 4, 0), right = min(Int((word.x + word.width) * Self.density) + 4, across)
            let low = max(Int((height - base - rows.font * 1.1) * Self.density), 0), high = min(low + Int(rows.font * 1.6 * Self.density), down)
            for y in low..<high {
                for x in left..<max(left, right) where data[y * across + x] > 100 {
                    ink.append((x, y, index, Self.isEdge(data, x, y, across, down)))
                }
            }
        }
        guard !ink.isEmpty else { return nil }
        var random = SystemRandomNumberGenerator()
        let edges = ink.filter(\.isEdge), half = depth / 2
        sparks = (0..<Self.sparkCount).map { index in
            // Лицо буквы, её задняя сторона и стенки между ними.
            let isWall = index % 10 < 5 && !edges.isEmpty, pile = isWall ? edges : ink
            let point = pile[(index * 7919 + Int.random(in: 0..<97, using: &random)) % pile.count]
            let z = isWall ? Float.random(in: -half...half) : (index % 10 < 9 ? -half : half)
            let x = CGFloat(point.x) + CGFloat.random(in: 0...1), y = CGFloat(point.y) + CGFloat.random(in: 0...1)
            return SIMD4(Float(x / Self.density - width / 2), Float(bottom + height - y / Self.density), z, Float(point.word))
        }
        self.centers = centers
    }

    private static func isEdge(_ data: UnsafePointer<UInt8>, _ x: Int, _ y: Int, _ across: Int, _ down: Int) -> Bool {
        guard x > 0, y > 0, x < across - 1, y < down - 1 else { return true }
        let at = y * across + x
        return min(data[at - 1], data[at + 1], data[at - across], data[at + across]) < 100
    }

    // MARK: Набор

    private struct Rows {
        var words: [(text: CTLine, x: CGFloat, width: CGFloat, row: Int)] = []
        var count = 1, font: CGFloat = 0
        var pitch: CGFloat { font * 1.22 }
    }

    /// Самый крупный шрифт, при котором фраза помещается в небо над морем.
    private static func fit(_ words: [String], _ scene: SeaScene) -> Rows? {
        guard !words.isEmpty else { return nil }
        let room = CGFloat(scene.window.x) - margin * 2, sky = CGFloat(scene.horizon + scene.deck) - 22
        var size = scene.largestFont
        while size > 12 {
            let rows = set(words, size, width: CGFloat(scene.window.x))
            if CGFloat(rows.count) * rows.pitch <= sky, rows.words.allSatisfy({ $0.width <= room }) { return rows }
            size -= 1.5
        }
        return set(words, 12, width: CGFloat(scene.window.x))
    }

    private static func set(_ words: [String], _ size: CGFloat, width: CGFloat) -> Rows {
        let font = font(size), space = size * 0.36
        var rows = Rows(), x: CGFloat = 0, first = 0
        rows.font = size
        func center() {
            let shift = (width - (x - space)) / 2
            for index in first..<rows.words.count { rows.words[index].x += shift }
        }
        for word in words {
            let text = typeset(word, font), length = CGFloat(CTLineGetTypographicBounds(text, nil, nil, nil))
            if x > 0, x + length > width - margin * 2 {
                center()
                (x, first) = (0, rows.words.count)
                rows.count += 1
            }
            rows.words.append((text, x, length, rows.count - 1))
            x += length + space
        }
        center()
        return rows
    }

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

    private static func typeset(_ text: String, _ font: CTFont) -> CTLine {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        let white = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [key: font, white: true]))
    }
}

/// Размеры сцены: где горизонт, как высоко глаза над водой и как далеко до букв.
struct SeaScene: Equatable, Sendable {
    let window: SIMD2<Float>
    var isStage: Bool { window.y > 500 }
    var horizon: Float { window.y * (isStage ? 0.60 : 0.66) }
    var deck: Float { window.y * (isStage ? 0.085 : 0.13) }
    var distance: Float { max(window.x * 1.15, window.y * 0.75) }
    var largestFont: CGFloat { isStage ? 62 : 40 }
    /// Поперечник искры.
    var spark: Float { isStage ? 1.9 : 1.25 }
}
