import Foundation

/// Фраза и её место в ролике, секунды. `text` — `nil`, пока перевод не готов; пустая фраза не звучит.
public struct Phrase: Sendable {
    public let at, end: Double
    public internal(set) var text: String?

    public init(at: Double, end: Double, text: String?) { (self.at, self.end, self.text) = (at, end, text) }
}

/// Готовый звук фразы: `at` — когда её сказать.
public struct Speech: Sendable {
    public internal(set) var at: Double
    public let length: Double
    public let sound: [Int16]
    public var end: Double { at + length }
}

/// Что говорить, когда и как быстро. То же расписание, что в `Script.kt` для Android: менять вместе.
public final class Script: @unchecked Sendable {
    public struct Task: Sendable {
        public let index: Int, text: String, speed: Double, steps: Int
    }

    /// Запас готового голоса и опоздание, после которого фразу лучше пропустить.
    public static let ahead = 90.0, late = 2.5
    private let ahead: Double
    /// Столько готовая фраза ещё едет до телевизора: ту, что не успеет, не готовим вовсе.
    private let road: Double
    public static let few = 4, many = 8
    private static let gap = 0.08, calm = 30.0
    /// Быстрее обычного голос говорит, только когда не укладывается. Отстал сильнее `behind` — фраза пропускается.
    static let fastest = 1.7, behind = 7.0

    private let lock = NSLock()
    private var phrases: [Phrase]
    private var ready: [Speech?]
    /// Сколько секунд занимает буква; уточняется по каждой готовой фразе.
    private var pace = 0.065
    /// Раньше этого места фразы не нужны: ролик перемотали сюда.
    private var from = 0.0
    private var said = -1
    /// Последняя фраза до перемотки: сказанное там на новое место не влияет.
    private var base = -1
    private var skipped: Set<Int> = []
    /// Меняется вместе с расписанием.
    private var turn = 0
    private var speed = 0.0

    /// Номер расписания и когда прозвучит каждая готовая фраза.
    public var plan: (turn: Int, slots: [(index: Int, at: Double, end: Double)]) {
        lock.withLock {
            var slots: [(index: Int, at: Double, end: Double)] = []
            for index in ready.indices where index > base {
                if let speech = ready[index] { slots.append((index, speech.at, speech.end)) }
            }
            return (turn, slots)
        }
    }

    /// Во сколько раз голос готовится быстрее, чем звучит.
    public var ratio: Double { lock.withLock { speed } }

    public init(_ phrases: [Phrase], ahead: Double = Script.ahead, road: Double = 0) {
        self.road = road
        self.phrases = phrases
        self.ahead = ahead
        ready = Array(repeating: nil, count: phrases.count)
    }

    /// Следующая фраза, которую пора приготовить; `nil` — запас уже есть. `isSparing` — беречь процессор.
    public func task(at position: Double, isSparing: Bool = false) -> Task? {
        lock.withLock {
            var free = 0.0
            for (index, phrase) in phrases.enumerated() {
                if let known = ready[index] {
                    if index > base { free = known.end }
                    continue
                }
                if phrase.text == "" || skipped.contains(index) { continue }
                let length = Double(phrase.text?.count ?? 0) * pace
                // Пока фраза готовится, ролик уходит вперёд: безнадёжные пропускаем.
                let work = speed > 0 ? length / speed : 0
                if index <= said || phrase.at + Self.late < position + work + road { continue }
                // Перевод идёт по порядку: дальше этой фразы готового ещё нет.
                guard let text = phrase.text, phrase.at <= position + ahead else { return nil }
                if free > phrase.at + Self.behind {
                    skipped.insert(index)
                    continue
                }
                let room = phrase.end - max(phrase.at, free) - Self.gap
                let isCalm = !isSparing && phrase.at - position > Self.calm && speed * Double(Self.few) / Double(Self.many) > 1.2
                return Task(
                    index: index, text: text,
                    speed: room <= 0 ? Self.fastest : min(max(length / room, 1), Self.fastest), steps: isCalm ? Self.many : Self.few
                )
            }
            return nil
        }
    }

    /// `isKept` — сам звук ещё понадобится здесь; иначе помним только его длину.
    public func keep(_ task: Task, _ sound: [Int16], rate: Double, spent: Double, isKept: Bool = true) {
        lock.withLock {
            let length = Double(sound.count) / rate, phrase = phrases[task.index]
            let before = ready[min(base + 1, task.index)..<task.index].last { $0 != nil }?.map { $0.end + Self.gap } ?? 0
            ready[task.index] = Speech(at: max(phrase.at, before), length: length, sound: isKept ? sound : [])
            turn += 1
            if length > 0.5 { pace = pace * 0.8 + length * task.speed / Double(task.text.count) * 0.2 }
            // Подробный голос дольше: считаем так, будто все фразы быстрые.
            if spent > 0, length > 0 {
                let now = length / spent * Double(task.steps) / Double(Self.few)
                speed = speed == 0 ? now : speed * 0.8 + now * 0.2
            }
        }
    }

    /// Место фразы в самом ролике.
    public func span(_ index: Int) -> (at: Double, end: Double) { lock.withLock { (phrases[index].at, phrases[index].end) } }

    /// Дальше в ролике услышаны ещё фразы.
    public func more(_ next: [Phrase]) {
        lock.withLock {
            phrases += next
            ready += Array(repeating: nil, count: next.count)
        }
    }

    /// Перевод фразы готов.
    public func tell(_ index: Int, _ text: String) {
        lock.withLock { if phrases.indices.contains(index) { phrases[index].text = text } }
    }

    /// Фраза, которой пора звучать. Каждая отдаётся один раз.
    public func due(at position: Double) -> Speech? {
        lock.withLock {
            for index in phrases.indices.dropFirst(said + 1) {
                guard let speech = ready[index] else {
                    if phrases[index].at > position { return nil }
                    continue
                }
                if speech.at > position { return nil }
                if speech.at < from || position - speech.at > Self.late { continue }
                said = index
                // Начали позже, чем собирались: всё следующее сдвигается, а не теряется.
                if position - speech.at > 0.1 {
                    ready[index]?.at = position
                    chain(index + 1, free: position + speech.length + Self.gap)
                }
                return ready[index]
            }
            return nil
        }
    }

    private func chain(_ first: Int, free: Double) {
        var free = free
        for index in ready.indices.dropFirst(first) {
            guard let speech = ready[index] else { continue }
            let at = max(phrases[index].at, free)
            ready[index]?.at = at
            free = at + speech.length + Self.gap
        }
        turn += 1
    }

    /// Вот-вот заговорит: оригинал пора приглушить.
    public func isNear(_ position: Double) -> Bool {
        lock.withLock {
            let next = phrases.indices.dropFirst(said + 1).lazy.compactMap { self.ready[$0] }.first { $0.at > position }
            return next.map { $0.at - position < 0.35 } ?? false
        }
    }

    /// Ролик перемотали. Готовое рядом остаётся.
    public func jump(to position: Double) {
        lock.withLock {
            from = position - 0.5
            said = (phrases.firstIndex { $0.at >= from } ?? phrases.count) - 1
            base = said
            skipped = []
            chain(base + 1, free: 0)
        }
    }

    /// Освобождает память от сказанного и от далёкого после перемотки.
    public func clean(around position: Double) {
        lock.withLock {
            for index in ready.indices {
                guard let speech = ready[index] else { continue }
                if speech.end < position - 30 || speech.at > position + ahead * 2 { ready[index] = nil }
            }
        }
    }

    /// На сколько секунд вперёд всё готово. Пустые и пропущенные фразы ждать незачем.
    public func supply(at position: Double) -> Double {
        lock.withLock {
            let gap = phrases.indices.first {
                phrases[$0].at >= position && ready[$0] == nil && phrases[$0].text != "" && !skipped.contains($0)
            }
            return gap.map { phrases[$0].at - position } ?? ahead
        }
    }

    /// Паузы внутри фразы, миллисекунды: начало и конец, подряд. По ним узнаём, где в звуке какое слово.
    public static func gaps(_ sound: [Int16], rate: Int) -> [Int] {
        let step = rate / 100, quiet = 0.02 * Double(Int16.max), least = 9
        guard step > 0 else { return [] }
        let isQuiet = stride(from: 0, to: sound.count - step + 1, by: step).map { from in
            (sound[from..<(from + step)].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(step)).squareRoot() <= quiet
        }
        var result: [Int] = [], start: Int?
        for (place, isStill) in isQuiet.enumerated() {
            if isStill { start = start ?? place } else {
                // Тишина до первого слова — не пауза.
                if let from = start, from > 0, place - from >= least { result += [from * 10, place * 10] }
                start = nil
            }
        }
        return result
    }

    /// Тишина по краям мешает уложиться в реплику; громкость у всех фраз одна.
    public static func trim(_ sound: UnsafeBufferPointer<Float>, rate: Int) -> [Int16] {
        let silence: Float = 0.01
        guard let first = sound.firstIndex(where: { abs($0) > silence }), let last = sound.lastIndex(where: { abs($0) > silence }) else { return [] }
        let gain = 0.9 / (sound.lazy.map(abs).max() ?? 1) * Float(Int16.max)
        return sound[max(0, first - rate / 50)..<min(sound.count, last + rate / 20)].map { Int16($0 * gain) }
    }
}
