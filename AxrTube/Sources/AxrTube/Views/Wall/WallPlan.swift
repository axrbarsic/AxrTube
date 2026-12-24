import CoreGraphics
import Foundation
import AxrTubeCore

/// Раскладка «Монолита»: текст идёт сплошняком, без абзацев. Каждая строка занимает всю ширину,
/// а строки вместе — всю высоту. Размер букв у каждой строки свой и зависит от того, сколько слов досталось экрану.
struct WallPlan: Sendable {
    /// Куда набирать и где стоят кнопки, которые первая строка обходит.
    struct Area: Equatable, Sendable {
        let size: CGSize
        var corner = CGSize.zero

        static let side: CGFloat = 8, edge: CGFloat = 4
        var width: CGFloat { max(size.width - Self.side * 2, 1) }
        var height: CGFloat { max(size.height - Self.edge * 2, 1) }
        /// Обычный размер букв. От него раскладка отступает, когда слов меньше или больше.
        var fontSize: CGFloat { min(max((width * height).squareRoot() * 0.1, 20), 46) }
        /// Строка, начатая на этой высоте: рядом с кнопками она короче.
        func width(at top: CGFloat) -> CGFloat { top < corner.height - 6 ? max(width - corner.width, width * 0.4) : width }
    }

    struct Word: Equatable, Sendable {
        let line: Int
        let text: String
        let start: TimeInterval
        /// Ширина при размере букв в одну точку.
        let width: CGFloat
    }

    struct Row: Equatable, Sendable {
        let words: Range<Int>
        let fontSize: CGFloat
        let width: CGFloat
    }

    struct Page: Equatable, Sendable {
        let words: Range<Int>
        let rows: [Row]
    }

    /// Пробел и высота строки в долях размера букв.
    static let space: CGFloat = 0.25, leading: CGFloat = 1
    /// Молчание, после которого текст начинается с нового экрана.
    private static let silence: TimeInterval = 5
    private static let longestRow = 12, mostWords = 120

    let area: Area
    let words: [Word]
    let pages: [Page]

    init(_ transcript: SpokenTranscript, area: Area, measure: (String) -> CGFloat = WallInk.width) {
        var known: [String: CGFloat] = [:], words: [Word] = [], last = -TimeInterval.infinity
        for line in transcript.lines {
            for word in line.words {
                let width = known[word.text] ?? max(measure(word.text), 0.2)
                known[word.text] = width
                // Реплики изредка заходят друг на друга, а искать слово по времени можно только в порядке.
                last = max(last, word.start)
                words.append(Word(line: line.id, text: word.text, start: last, width: width))
            }
        }
        var pages: [Page] = [], first = 0
        while first < words.count {
            let page = Self.page(from: first, words, area)
            pages.append(page)
            first = page.words.upperBound
        }
        (self.area, self.words, self.pages) = (area, words, pages)
    }

    // MARK: Что звучит

    /// Последнее начавшееся слово.
    func word(at time: TimeInterval) -> Int? {
        let after = Self.search(words.count) { words[$0].start > time }
        return after > 0 ? after - 1 : nil
    }

    func page(of word: Int) -> Int { max(Self.search(pages.count) { pages[$0].words.lowerBound > word } - 1, 0) }

    /// Экран сменяется чуть раньше первого своего слова, чтобы глаз успел за голосом.
    func page(at time: TimeInterval) -> Int {
        guard let word = word(at: time) else { return 0 }
        let page = page(of: word), next = word + 1
        guard next < words.count, next == pages[page].words.upperBound else { return page }
        let last = words[word].start, soon = words[next].start
        return time >= max(soon - 0.35, (last + soon) / 2) ? page + 1 : page
    }

    /// Первый номер, для которого условие выполнено; до него оно не выполнено ни разу.
    private static func search(_ count: Int, _ isAfter: (Int) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if isAfter(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    // MARK: Набор

    private struct Step { var cost: CGFloat, height: CGFloat, from: Int }

    /// Перебирает, где закончить экран и где перенести строки, и берёт самый ровный вариант.
    private static func page(from first: Int, _ words: [Word], _ area: Area) -> Page {
        var limit = min(words.count, first + mostWords)
        if let pause = (first + 1..<max(limit, first + 1)).first(where: { words[$0].start - words[$0 - 1].start > silence }) { limit = pause }
        let count = limit - first, ideal = area.fontSize * Self.ease(words[first..<limit].prefix(24))
        let mostRows = min(count, Int(area.height / (ideal * leading) * 1.6) + 1)
        var table = [[Step?]](repeating: [Step?](repeating: nil, count: count + 1), count: mostRows + 1)
        table[0][0] = Step(cost: 0, height: 0, from: 0)
        var best: (cost: CGFloat, rows: Int, end: Int)?
        for row in 1...mostRows {
            for start in 0..<count {
                guard let before = table[row - 1][start] else { continue }
                var width: CGFloat = 0
                let room = area.width(at: before.height)
                for end in start + 1...min(count, start + longestRow) {
                    width += words[first + end - 1].width + (end > start + 1 ? space : 0)
                    let size = room / width, off = log(size / ideal)
                    let step = Step(cost: before.cost + off * off + (off > 0.8 ? 60 * (off - 0.8) : 0), height: before.height + size * leading, from: start)
                    if step.cost < table[row][end]?.cost ?? .infinity { table[row][end] = step }
                }
            }
            for end in 1...count {
                guard let step = table[row][end] else { continue }
                // Буквы можно чуть вытянуть или сплющить, но заметно это быть не должно.
                let stretch = log(area.height / step.height)
                let cost = step.cost / CGFloat(row) + min(stretch * stretch * 9, 2 + abs(stretch)) + ending(first + end, limit, isCut: count == mostWords, words)
                if cost < best?.cost ?? .infinity { best = (cost, row, end) }
            }
        }
        guard let best else { return Page(words: first..<limit, rows: [Row(words: first..<limit, fontSize: ideal, width: area.width)]) }
        var rows: [Row] = [], end = best.end
        for row in stride(from: best.rows, to: 0, by: -1) {
            guard let step = table[row][end] else { break }
            let line = first + step.from..<first + end
            let width = words[line].reduce(0) { $0 + $1.width } + space * CGFloat(line.count - 1)
            let room = area.width(at: table[row - 1][step.from]?.height ?? 0)
            rows.insert(Row(words: line, fontSize: room / width, width: room), at: 0)
            end = step.from
        }
        return Page(words: first..<first + best.end, rows: rows)
    }

    /// Быстрая речь набирается мельче, неторопливая крупнее.
    private static func ease(_ words: ArraySlice<Word>) -> CGFloat {
        guard let first = words.first, let last = words.last, words.count > 5, last.start > first.start else { return 1 }
        let rate = Double(words.count - 1) / (last.start - first.start)
        return CGFloat(min(max(pow(rate / 2.4, -0.3), 0.84), 1.22))
    }

    /// Экран лучше закончить вместе с предложением и не оставлять следующему пару слов.
    private static func ending(_ end: Int, _ limit: Int, isCut: Bool, _ words: [Word]) -> CGFloat {
        guard end < limit else { return 0 }
        let orphans: CGFloat = !isCut && limit - end < 7 ? 0.6 : 0
        if words[end - 1].text.last.map({ ".!?…".contains($0) }) == true { return orphans }
        return orphans + (words[end].line != words[end - 1].line ? 0.015 : 0.03)
    }
}
