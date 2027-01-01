import Foundation

/// Фраза и её место в ролике, секунды. `text` — `nil`, пока перевод не готов; пустая фраза не звучит.
public struct Phrase: Sendable {
    public let at, end: Double
    public internal(set) var text: String?
    /// Номер голоса: у каждого человека в ролике свой. `nil` — ещё неизвестно, кто говорит, или голос один на всех.
    var voice: Int?

    public init(at: Double, end: Double, text: String?) { (self.at, self.end, self.text) = (at, end, text) }
}

/// Готовый звук фразы: `at` — когда её сказать.
public struct Speech: Sendable {
    public internal(set) var at: Double
    public let length: Double
    public let sound: [Int16]
    var voice: Int?
    public var end: Double { at + length }
}

/// Что говорить, когда и как быстро. То же расписание, что в `Script.kt` для Android: менять вместе.
public final class Script: @unchecked Sendable {
    public struct Task: Sendable {
        public let index: Int, text: String, speed: Double, steps: Int, voice: Int?
    }

    /// Запас готового голоса и опоздание, после которого фразу лучше пропустить.
    public static let ahead = 90.0, late = 2.5
    private let ahead: Double
    /// Столько готовая фраза ещё едет до телевизора: ту, что не успеет, не готовим вовсе.
    private let road: Double
    public static let few = 4, many = 8
    private static let gap = 0.08
    /// Ближе этого говорим быстрым голосом, дальше есть время на подробный.
    private let calm: Double
    /// Быстрее обычного голос говорит, только когда не укладывается. Отстал сильнее `behind` — фраза пропускается.
    static let fastest = 1.7, behind = 7.0
    /// Ближе этого голос не выясняем: фразу ещё надо успеть приготовить. `common` — сказано общим голосом.
    private static let patience = 8.0, common = -1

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
    /// Кто говорит, ещё выясняется: фразы, до которых далеко, подождут.
    private var isCasting = false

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

    public init(_ phrases: [Phrase], ahead: Double = Script.ahead, road: Double = 0, calm: Double = 30) {
        self.calm = calm
        self.road = road
        self.phrases = phrases
        self.ahead = ahead
        ready = Array(repeating: nil, count: phrases.count)
    }

    /// Голоса фраз по номерам; `isWhole` — больше ничего не выяснится.
    public func cast(_ voices: [Int: Int], isWhole: Bool, at position: Double) {
        lock.withLock {
            isCasting = !isWhole
            for (index, voice) in voices where phrases.indices.contains(index) && phrases[index].voice != voice {
                phrases[index].voice = voice
                // Готовое чужим голосом переделываем, если время ещё есть.
                let isOther = ready[index].map { $0.voice != nil && $0.voice != voice } ?? false
                if index > said, phrases[index].at > position + Self.patience, isOther { ready[index] = nil }
            }
        }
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
                if isCasting, phrase.voice == nil, phrase.at > position + Self.patience { return nil }
                if free > phrase.at + Self.behind {
                    skipped.insert(index)
                    continue
                }
                let room = phrase.end - max(phrase.at, free) - Self.gap
                let isCalm = !isSparing && phrase.at - position > calm && speed * Double(Self.few) / Double(Self.many) > 1.2
                return Task(
                    index: index, text: text,
                    speed: room <= 0 ? Self.fastest : min(max(length / room, 1), Self.fastest), steps: isCalm ? Self.many : Self.few,
                    voice: phrase.voice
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
            ready[task.index] = Speech(at: max(phrase.at, before), length: length, sound: isKept ? sound : [], voice: task.voice ?? Self.common)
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
}
