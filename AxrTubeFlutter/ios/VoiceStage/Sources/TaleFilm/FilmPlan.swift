import CoreGraphics
import CoreText
import Foundation

/// Слово видео: когда звучит и как стоит в тексте.
public struct FilmWord: Sendable {
    let text: String
    let at: Double
    let isJoined, startsParagraph: Bool

    public init(text: String, at: Double, isJoined: Bool, startsParagraph: Bool) {
        (self.text, self.at, self.isJoined, self.startsParagraph) = (text, at, isJoined, startsParagraph)
    }
}

/// Размеры и цвета квадрата. Те же числа в `FilmLook.kt`.
enum FilmLook {
    static let side = 1080, fps = 30
    static let margin = 84.0, line = 96.0, paragraph = 44.0, font = 66.0, space = 24.0, halo = 11.0
    /// Здесь держится строка, которую читают, если считать сверху.
    static let eye = 470.0, fade = 230.0
}

/// Где на длинной ленте стоит каждое слово. Координаты сверху вниз.
struct FilmLayout {
    struct Place {
        let line: Int
        let rect: CGRect
        let glyphs: CTLine
    }

    let places: [Place]
    private let words: [FilmWord]

    init(_ words: [FilmWord]) {
        self.words = words
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, FilmLook.font, nil)!
        func line(_ text: String) -> CTLine {
            let look = [kCTFontAttributeName: font, kCTForegroundColorFromContextAttributeName: true] as CFDictionary
            return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, look)!)
        }
        func width(_ line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }
        let space = FilmLook.space, room = Double(FilmLook.side) - FilmLook.margin * 2
        var places: [Place] = [], x = 0.0, y = 0.0, row = 0
        for word in words {
            let glyphs = line(word.text), size = width(glyphs), gap = word.isJoined || x == 0 ? 0 : space
            if word.startsParagraph, !places.isEmpty {
                (x, y, row) = (0, y + FilmLook.line + FilmLook.paragraph, row + 1)
            } else if x > 0, x + gap + size > room {
                (x, y, row) = (0, y + FilmLook.line, row + 1)
            } else {
                x += gap
            }
            // Арабский и иврит читают справа налево.
            let isBackward = CTLineGetGlyphRuns(glyphs) as? [CTRun]
            let turned = isBackward?.contains { CTRunGetStatus($0).contains(.rightToLeft) } ?? false
            let left = turned ? room - x - size : x
            places.append(Place(line: row, rect: CGRect(x: FilmLook.margin + left, y: y, width: size, height: FilmLook.line), glyphs: glyphs))
            x += size
        }
        self.places = places
    }

    /// Последнее слово, которое уже началось.
    func word(at time: Double) -> Int {
        var low = 0, high = words.count
        while low < high {
            let middle = (low + high) / 2
            if words[middle].at <= time { low = middle + 1 } else { high = middle }
        }
        return low - 1
    }
}
