#if os(iOS)
import Foundation
import VoiceScript
@_exported import class VoiceInterpreter.Ear
@_exported import class VoiceInterpreter.Interpreter
@_exported import struct VoiceScript.Phrase

/// Ролик, поверх которого говорит голос.
@MainActor
public protocol DubbedPlayer: AnyObject {
    var place: Double { get }
    var pace: Float { get }
    var isSounding: Bool { get }
    var id: String? { get }
    /// Приложение свёрнуто: iPhone закрывает тех, кто в это время занимает процессор целиком.
    var isAway: Bool { get }
    var softness: Float { get set }
}

/// Русский голос поверх ролика. Готовит фразы заранее на своей очереди, говорит их по часам плеера,
/// а оригинал на это время делает тише.
@MainActor
public final class Dubber {
    /// `plan` — номер фразы, начало и конец в миллисекундах, подряд; пусто, если ничего не сдвинулось.
    public var news: ((_ id: String, _ supply: Double, _ ratio: Double, _ talks: Bool, _ plan: [Int], _ problem: String?) -> Void)?
    /// Готовые фразы, которые прозвучат на телевизоре.
    public var pieces: ((_ id: String, _ piece: Piece) -> Void)?
    private let player: any DubbedPlayer
    private var away: AwayPlayer?
    private var job: Job?
    /// Сколько голоса готово в фоне и чем занят процессор: для журнала.
    public var note: ((_ id: String, _ text: String) -> Void)?
    /// Запас для телевизора больше: телефон быстро сворачивают, а свёрнутым он готовит голос вдвое медленнее, чем надо.
    /// Поэтому, пока приложение на экране, сначала набираем запас быстрым голосом.
    private static let far = 900.0, road = 3.0, calm = 300.0

    public init(_ player: any DubbedPlayer) { self.player = player }

    /// `isAway` — ролик идёт на телевизоре: голос здесь только готовится.
    public func start(id: String, folder: String, speaker: Int, phrases: [Phrase], isAway: Bool) {
        stop()
        away = isAway ? AwayPlayer(id: id, player) : nil
        let out: ((Piece) -> Void)? = isAway ? { [weak self] in self?.pieces?(id, $0) } : nil
        let script = isAway ? Script(phrases, ahead: Self.far, road: Self.road, calm: Self.calm) : Script(phrases)
        let job = Job(id, script, away ?? player, out, { [weak self] in self?.note?(id, $0) }) { [weak self] in
            self?.news?(id, $0, $1, $2, $3, $4)
        }
        self.job = job
        job.start(folder: folder, speaker: speaker)
    }

    /// Телевизор рассказал, где сейчас ролик.
    public func follow(id: String, place: Double, isPlaying: Bool) {
        if let away, away.id == id { away.tell(place, isPlaying: isPlaying) }
    }

    /// Готов перевод ещё нескольких фраз.
    public func add(id: String, _ texts: [(place: Int, text: String)]) {
        guard let job, job.id == id else { return }
        texts.forEach { job.script.tell($0.place, $0.text) }
    }

    /// У каждого человека в ролике свой голос.
    public func cast(id: String, _ voices: [Int: Int], isWhole: Bool) {
        guard let job, job.id == id else { return }
        job.script.cast(voices, isWhole: isWhole, at: (away ?? player).place)
    }

    /// Дальше в ролике услышаны ещё фразы.
    public func more(id: String, _ phrases: [Phrase]) {
        if let job, job.id == id { job.script.more(phrases) }
    }

    public func stop() {
        job?.stop()
        job = nil
        away = nil
    }
}

/// То, что видят и экран, и очередь голоса.
private final class Shared: @unchecked Sendable {
    private let lock = NSLock()
    private var state = (isOn: true, position: 0.0, isAway: false, rate: 0)

    var now: (isOn: Bool, position: Double, isAway: Bool, rate: Int) { lock.withLock { state } }
    func see(_ position: Double, isAway: Bool) { lock.withLock { (state.position, state.isAway) = (position, isAway) } }
    func tune(_ rate: Int) { lock.withLock { state.rate = rate } }
    func stop() { lock.withLock { state.isOn = false } }
}

@MainActor
private final class Job {
    /// Одна очередь на всех: две модели разом заняли бы гигабайт памяти.
    private static let work = DispatchQueue(label: "axr.dub", qos: .userInitiated)
    private static let quiet: Float = 0.18

    let id: String
    let script: Script
    private let player: any DubbedPlayer
    private let tell: (Double, Double, Bool, [Int], String?) -> Void
    private let shared = Shared()
    private let out: ((Piece) -> Void)?
    private let note: (String) -> Void
    private var speaker: (any Mouth)?
    private var clock: Task<Void, Never>?
    private var volume: Float = 1
    private var seen: (place: Double, at: TimeInterval)?
    private var told = 0.0
    private var talked = false
    private var turn = -1

    init(
        _ id: String, _ script: Script, _ player: any DubbedPlayer, _ out: ((Piece) -> Void)?,
        _ note: @escaping (String) -> Void,
        _ tell: @escaping (Double, Double, Bool, [Int], String?) -> Void
    ) {
        (self.id, self.script, self.player, self.out, self.note, self.tell) = (id, script, player, out, note, tell)
    }

    func start(folder: String, speaker: Int) {
        shared.see(player.place, isAway: player.isAway)
        script.jump(to: player.place)
        let isAway = out != nil
        Self.work.async { [script, shared, weak self] in
            guard shared.now.isOn else { return }
            guard let voice = Voice(folder: folder, speaker: speaker) else {
                return DispatchQueue.main.async { if let self, self.shared.now.isOn { self.tell(0, 0, false, [], "модель не открылась") } }
            }
            shared.tune(voice.rate)
            Self.prepare(voice, script, shared, isKept: !isAway) { text in
                DispatchQueue.main.async { self?.note(text) }
            } hand: { piece in
                DispatchQueue.main.async { if let self, self.shared.now.isOn { self.out?(piece) } }
            }
        }
        clock = Task { [weak self] in
            while !Task.isCancelled, let self {
                let isPlaying = player.isSounding && player.id == id
                step(isPlaying)
                try? await Task.sleep(for: .milliseconds(isPlaying ? 30 : 150))
            }
        }
    }

    private nonisolated static func prepare(
        _ voice: Voice, _ script: Script, _ shared: Shared, isKept: Bool, note: (String) -> Void, hand: (Piece) -> Void
    ) {
        var budget = Budget(), tally = Tally()
        while case let now = shared.now, now.isOn {
            if let text = tally.look(isAway: now.isAway) { note(text) }
            // Свёрнутому приложению процессор отмерен: лишнее iPhone карает закрытием, и голос пропал бы совсем.
            if !now.isAway { budget.reset() } else if !budget.hasRoom() {
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            guard let task = script.task(at: now.position, isSparing: now.isAway) else {
                Thread.sleep(forTimeInterval: 0.15)
                continue
            }
            let effort = Effort(), own = Effort.processor
            let sound = autoreleasepool { voice.say(task) }
            let spent = effort.spent
            budget.spent(Effort.processor - own)
            tally.add(own: Effort.processor - own, speech: Double(sound.count) / Double(voice.rate))
            script.keep(task, sound, rate: Double(voice.rate), spent: spent, isKept: isKept)
            if !isKept, let packed = autoreleasepool(invoking: { OpusPack.pack(sound, rate: voice.rate) ?? Adts.pack(sound, rate: voice.rate) }) {
                let span = script.span(task.index)
                hand(Piece(index: task.index, at: span.at, end: span.end, text: task.text, sound: packed))
            }
        }
    }

    private func step(_ isPlaying: Bool) {
        let now = player.place, time = ProcessInfo.processInfo.systemUptime, speed = max(player.pace, 0)
        // Место прыгнуло дальше, чем ролик успел бы пройти сам: это перемотка.
        if let seen, now < seen.place - 0.4 || now - seen.place > (time - seen.at) * Double(max(speed, 1)) + 1.2 {
            hush()
            script.jump(to: now)
        }
        seen = (now, time)
        shared.see(now, isAway: player.isAway)
        if speaker?.isOver == true { hush() }
        if isPlaying, speaker == nil, let speech = script.due(at: now) {
            speaker = out == nil ? Speaker(speech, rate: shared.now.rate) : Mime(end: speech.end, player: player)
        }
        speaker?.follow(isPlaying: isPlaying, speed: speed)
        fade(speaker != nil || script.isNear(now) ? Self.quiet : 1)
        // Раз в секунду, а о начале и конце фразы сразу: по ним светится значок.
        let talks = speaker != nil && isPlaying
        if time - told > 1 || talks != talked {
            (told, talked) = (time, talks)
            script.clean(around: now)
            let plan = script.plan, isNew = plan.turn != turn
            turn = plan.turn
            let slots = isNew ? plan.slots.flatMap { [$0.index, Int($0.at * 1000), Int($0.end * 1000)] } : []
            tell(script.supply(at: now), script.ratio, talks, slots, nil)
        }
    }

    private func hush() {
        speaker?.stop()
        speaker = nil
    }

    /// Громкость оригинала меняется плавно, за четверть секунды.
    private func fade(_ goal: Float) {
        guard abs(goal - volume) > 0.001 else { return }
        volume = goal < volume ? max(goal, volume - 0.1) : min(goal, volume + 0.1)
        player.softness = volume
    }

    func stop() {
        shared.stop()
        clock?.cancel()
        hush()
        player.softness = 1
    }
}
#endif
