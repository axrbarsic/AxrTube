import Foundation

/// Чем слово кода отличается на вид.
public enum CodeInk: UInt8, CaseIterable, Sendable {
    case plain = 1, keyword, type, call, string, number, comment, sign
}

/// Слово кода между пробелами: подсветка внутри него может меняться.
public struct CodeWord: Equatable, Sendable {
    public struct Run: Equatable, Sendable {
        public var text: String
        public let ink: CodeInk
    }

    /// Сколько пробелов стоит перед словом.
    public let gap: Int
    public let runs: [Run]
    public var length: Int { runs.reduce(0) { $0 + $1.text.count } }
}

/// Разбирает Swift ровно настолько, чтобы его раскрасить.
public enum CodeLexer {
    /// Длиннее слово не помещается в строку телефона и переносится частями.
    static let widestWord = 26

    private static let keywords = Set("""
    actor any as associatedtype async await break case catch class continue convenience default defer deinit do else enum extension \
    fallthrough false fileprivate final for func get guard if import in indirect init inout internal is isolated lazy let mutating nil \
    nonisolated open operator override package private protocol public repeat required rethrows return self Self set some static struct \
    subscript super switch throw throws true try typealias unowned var weak where while willSet didSet
    """.split(separator: " ").map(String.init))

    /// - Parameter isQuoted: строка лежит внутри текста в тройных кавычках.
    public static func words(_ line: String, isQuoted: Bool = false) -> [CodeWord] {
        let runs = isQuoted ? [CodeWord.Run(text: line, ink: .string)] : runs(Array(line))
        var words: [CodeWord] = [], current: [CodeWord.Run] = [], gap = 0
        func flush() {
            if !current.isEmpty { words += pieces(CodeWord(gap: gap, runs: current)); gap = 0 }
            current = []
        }
        for run in runs {
            for letter in run.text {
                if letter.isWhitespace { flush(); gap += letter == "\t" ? 4 : 1; continue }
                if current.last?.ink == run.ink { current[current.count - 1].text.append(letter) } else { current.append(.init(text: String(letter), ink: run.ink)) }
            }
        }
        flush()
        return words
    }

    private static func runs(_ line: [Character]) -> [CodeWord.Run] {
        var runs: [CodeWord.Run] = [], at = 0
        func take(_ ink: CodeInk, while fits: (Character) -> Bool) {
            let from = at
            at += 1
            while at < line.count, fits(line[at]) { at += 1 }
            runs.append(.init(text: String(line[from..<at]), ink: ink))
        }
        while at < line.count {
            let letter = line[at]
            if letter == "/", at + 1 < line.count, line[at + 1] == "/" {
                runs.append(.init(text: String(line[at...]), ink: .comment))
                break
            } else if letter == "\"" {
                var isEscaped = false, isOpen = true
                take(.string) { next in
                    guard isOpen else { return false }
                    if !isEscaped, next == "\"" { isOpen = false }
                    isEscaped = !isEscaped && next == "\\"
                    return true
                }
            } else if letter == "@" || letter == "#" {
                take(.keyword, while: isName)
            } else if letter.isASCII, letter.isNumber {
                take(.number) { $0.isHexDigit || "xob_.".contains($0) }
            } else if isName(letter) {
                let from = at, isMember = from > 0 && line[from - 1] == "."
                while at < line.count, isName(line[at]) { at += 1 }
                let name = String(line[from..<at])
                let ink: CodeInk = !isMember && keywords.contains(name) ? .keyword : letter.isUppercase ? .type
                    : at < line.count && line[at] == "(" ? .call : .plain
                runs.append(.init(text: name, ink: ink))
            } else {
                take(letter.isWhitespace ? .plain : .sign) { letter.isWhitespace ? $0.isWhitespace : !isName($0) && !$0.isWhitespace && !"\"@#/".contains($0) }
            }
        }
        return runs
    }

    private static func isName(_ letter: Character) -> Bool { letter.isLetter || letter.isNumber || letter == "_" || letter == "$" }

    /// Длинное слово вроде `player.currentItem?.loadedTimeRanges` делится по границам подсветки.
    private static func pieces(_ word: CodeWord) -> [CodeWord] {
        guard word.length > widestWord else { return [word] }
        var words: [CodeWord] = [], runs: [CodeWord.Run] = [], length = 0
        for run in word.runs {
            var rest = Substring(run.text)
            while !rest.isEmpty {
                if length > 0, length + min(rest.count, widestWord) > widestWord {
                    words.append(CodeWord(gap: words.isEmpty ? word.gap : 0, runs: runs))
                    (runs, length) = ([], 0)
                }
                let part = rest.prefix(widestWord)
                runs.append(.init(text: String(part), ink: run.ink))
                length += part.count
                rest = rest.dropFirst(part.count)
            }
        }
        return words + [CodeWord(gap: words.isEmpty ? word.gap : 0, runs: runs)]
    }
}
