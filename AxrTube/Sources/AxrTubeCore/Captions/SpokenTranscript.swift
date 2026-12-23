import Foundation

/// Слово и момент, когда его произносят.
public struct SpokenWord: Equatable, Sendable {
    public let text: String
    public let start: TimeInterval
}

/// Фраза бегущей стенограммы: одна–три строки на экране.
public struct SpokenLine: Identifiable, Equatable, Sendable {
    public let id: Int
    public let words: [SpokenWord]
    public var start: TimeInterval { words[0].start }

    /// Какое слово звучит; `nil`, пока фраза не началась.
    public func word(at time: TimeInterval) -> Int? { words.lastIndex { $0.start <= time } }
}

/// Реплики субтитров, разложенные по словам и собранные во фразы.
public struct SpokenTranscript: Equatable, Sendable {
    public let lines: [SpokenLine]

    /// Длиннее этого фраза не помещается в три строки крупного текста.
    private static let maximumLength = 80
    /// Точка заканчивает фразу, если в ней уже есть что показать.
    private static let sentenceLength = 28
    /// Молчание, после которого начинается новая фраза.
    private static let pause: TimeInterval = 1.2

    public init(cues: [CaptionCue]) {
        var lines: [SpokenLine] = [], words: [SpokenWord] = [], length = 0
        func flush() {
            if !words.isEmpty { lines.append(SpokenLine(id: lines.count, words: words)) }
            (words, length) = ([], 0)
        }
        for word in cues.flatMap(Self.words) {
            if let last = words.last {
                let ended = last.text.last.map { ".!?…".contains($0) } == true && length >= Self.sentenceLength
                if ended || length + word.text.count > Self.maximumLength || word.start - last.start > Self.pause + 1 { flush() }
            }
            words.append(word)
            length += word.text.count + 1
        }
        flush()
        self.lines = lines
    }

    public func line(at time: TimeInterval) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? low - 1 : nil
    }

    /// Когда подсветка перейдёт на следующее слово.
    public func nextStart(after time: TimeInterval) -> TimeInterval? {
        let index = line(at: time)
        if let index, let word = lines[index].words.first(where: { $0.start > time }) { return word.start }
        let next = index.map { $0 + 1 } ?? 0
        return lines.indices.contains(next) ? lines[next].start : nil
    }

    /// Время слов известно только у распознанной речи. У авторских субтитров и перевода
    /// оно делится внутри реплики по длине слов: чем длиннее слово, тем дольше оно звучит.
    private static func words(of cue: CaptionCue) -> [SpokenWord] {
        let texts = cue.text.split(whereSeparator: \.isWhitespace).map(String.init)
        if let times = cue.wordTimes, times.count == texts.count {
            return zip(texts, times).map(SpokenWord.init)
        }
        let total = Double(texts.reduce(0) { $0 + $1.count + 1 })
        // Последнее слово долго висеть не должно: медленнее 9 знаков в секунду не говорят.
        let span = min(cue.endTime - cue.startTime, total / 9)
        var passed = 0.0
        return texts.map { text in
            defer { passed += Double(text.count + 1) }
            return SpokenWord(text: text, start: cue.startTime + span * passed / max(total, 1))
        }
    }
}
