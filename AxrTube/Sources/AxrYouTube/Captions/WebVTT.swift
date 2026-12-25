import Foundation

/// Разбор субтитров WebVTT, включая «бегущие» распознанные субтитры YouTube.
///
/// Распознанная реплика приходит блоком из двух строк: прежний текст и новые слова
/// с меткой времени у каждого. Между такими блоками стоят снимки по 10 мс,
/// которые только повторяют текст.
public enum WebVTT {
    /// Простая запись реплик, которую читает `cues(in:)`: так текст лежит на полке телефона.
    package static func text(_ cues: [CaptionCue]) -> String {
        func clock(_ time: TimeInterval) -> String {
            let total = Int((max(time, 0) * 1000).rounded())
            return String(format: "%02d:%02d:%02d.%03d", total / 3_600_000, total / 60_000 % 60, total / 1000 % 60, total % 1000)
        }
        func safe(_ text: String) -> String {
            text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
        }
        return "WEBVTT\n\n" + cues.map { "\(clock($0.startTime)) --> \(clock($0.endTime))\n\(safe($0.text))\n" }.joined(separator: "\n")
    }

    public static func cues(in text: String) -> [CaptionCue] {
        let blocks = blocks(in: text).filter { $0.end > $0.start }
        let isRolling = blocks.contains(where: \.hasWordTimes)
        let cues = blocks.flatMap { block -> [CaptionCue] in
            if block.hasWordTimes { return phrases(block) }
            if isRolling, block.end - block.start <= snapshotLength { return [] }
            let shown = plain(block.lines.joined(separator: "\n")).trimmingCharacters(in: .whitespacesAndNewlines)
            return shown.isEmpty ? [] : [CaptionCue(startTime: block.start, endTime: block.end, text: shown)]
        }.sorted { $0.startTime < $1.startTime }
        return isRolling ? joined(cues) : cues
    }

    // MARK: Блоки

    private struct Block {
        let start, end: TimeInterval
        var lines: [Substring] = []
        var hasWordTimes: Bool { lines.contains { $0.contains(wordTime) } }
    }

    private static let snapshotLength: TimeInterval = 0.05
    nonisolated(unsafe) private static let wordTime = /<(\d{2}:\d{2}:\d{2}\.\d+)>/

    private static func blocks(in text: String) -> [Block] {
        var blocks: [Block] = []
        var isOpen = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if line.contains("-->") {
                let bounds = line.firstMatch(of: /([\d:.]+)\s+-->\s+([\d:.]+)/)
                if let start = bounds.flatMap({ time($0.1) }), let end = bounds.flatMap({ time($0.2) }) {
                    blocks.append(Block(start: start, end: end))
                    isOpen = true
                } else {
                    isOpen = false
                }
            } else if isOpen {
                // Пустая строка закрывает блок, но YouTube иногда ставит её и перед текстом.
                if line.allSatisfy(\.isWhitespace) {
                    isOpen = blocks[blocks.count - 1].lines.isEmpty
                } else {
                    blocks[blocks.count - 1].lines.append(line)
                }
            }
        }
        return blocks
    }

    /// «MM:SS.mmm» или «HH:MM:SS.mmm» в секундах.
    private static func time(_ text: Substring) -> TimeInterval? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard 2...3 ~= parts.count, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    // MARK: Распознанная речь

    /// Слова одной группы начинаются не дальше чем через 0,75 с от первого: группа
    /// остаётся похожей на фразу для перевода и не убегает от звука.
    private static let phraseSpan: TimeInterval = 0.75
    /// Насколько раньше последнего слова можно показать всю группу.
    private static let headStart: TimeInterval = 0.2

    private static func phrases(_ block: Block) -> [CaptionCue] {
        // Прежние строки уже показаны прошлыми блоками, новые слова только в последней.
        guard let line = block.lines.last, line.contains(wordTime) else { return [] }
        var words: [(time: TimeInterval, text: String)] = []
        var from = line.startIndex, spokenAt = block.start
        func add(_ part: Substring) {
            let text = plain(String(part)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !text.isEmpty { words.append((min(max(spokenAt, block.start), block.end), text)) }
        }
        for mark in line.matches(of: wordTime) {
            add(line[from..<mark.range.lowerBound])
            (from, spokenAt) = (mark.range.upperBound, time(mark.1) ?? spokenAt)
        }
        add(line[from...])

        var groups: [[(time: TimeInterval, text: String)]] = []
        for word in words {
            if let first = groups.last?.first, word.time - first.time <= phraseSpan {
                groups[groups.count - 1].append(word)
            } else {
                groups.append([word])
            }
        }
        return groups.map { group in
            let first = group[0].time, last = group[group.count - 1].time
            return CaptionCue(
                startTime: first, endTime: block.end, text: group.map(\.text).joined(separator: " "),
                activationTime: min(max(first, block.end - 0.01), max(first, last - headStart)),
                // Метка может накрывать сразу два слова: они начинаются вместе.
                wordTimes: group.flatMap { word in word.text.split(separator: " ").map { _ in word.time } }
            )
        }
    }

    /// Реплика живёт до появления следующей: без наложений и пустых промежутков.
    private static func joined(_ cues: [CaptionCue]) -> [CaptionCue] {
        cues.indices.map { index in
            guard index + 1 < cues.count else { return cues[index] }
            let cue = cues[index]
            return CaptionCue(
                startTime: cue.startTime,
                endTime: max(cue.effectiveActivationTime + 0.01, cues[index + 1].effectiveActivationTime),
                text: cue.text, activationTime: cue.activationTime, wordTimes: cue.wordTimes
            )
        }
    }

    // MARK: Текст

    private static let symbols = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "]

    /// Без разметки `<b>`, `<c.yellow>` и с настоящими знаками вместо `&amp;` и `&#39;`.
    private static func plain(_ text: String) -> String {
        text.replacing(/<[^>]*>?/, with: "").replacing(/&(?:#x([0-9A-Fa-f]+)|#(\d+)|(\w+));/) { match in
            let code = match.1.flatMap { UInt32($0, radix: 16) } ?? match.2.flatMap { UInt32($0) }
            return code.flatMap(Unicode.Scalar.init).map { String($0) }
                ?? match.3.flatMap { symbols[String($0)] } ?? String(match.0)
        }
    }
}
