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
    private let player: any DubbedPlayer
    private var job: Job?

    public init(_ player: any DubbedPlayer) { self.player = player }

    public func start(id: String, folder: String, speaker: Int, phrases: [Phrase]) {
        stop()
        let job = Job(id, Script(phrases), player) { [weak self] in self?.news?(id, $0, $1, $2, $3, $4) }
        self.job = job
        job.start(folder: folder, speaker: speaker)
    }

    /// Готов перевод ещё нескольких фраз.
    public func add(id: String, _ texts: [(place: Int, text: String)]) {
        guard let job, job.id == id else { return }
        texts.forEach { job.script.tell($0.place, $0.text) }
    }

    /// Дальше в ролике услышаны ещё фразы.
    public func more(id: String, _ phrases: [Phrase]) {
        if let job, job.id == id { job.script.more(phrases) }
    }

    public func stop() {
        job?.stop()
        job = nil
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
    private var speaker: Speaker?
    private var clock: Task<Void, Never>?
    private var volume: Float = 1
    private var seen: (place: Double, at: TimeInterval)?
    private var told = 0.0
    private var talked = false
    private var turn = -1

    init(_ id: String, _ script: Script, _ player: any DubbedPlayer, _ tell: @escaping (Double, Double, Bool, [Int], String?) -> Void) {
        (self.id, self.script, self.player, self.tell) = (id, script, player, tell)
    }

    func start(folder: String, speaker: Int) {
        shared.see(player.place, isAway: player.isAway)
        script.jump(to: player.place)
        Self.work.async { [script, shared, weak self] in
            guard shared.now.isOn else { return }
            guard let voice = Voice(folder: folder, speaker: speaker) else {
                return DispatchQueue.main.async { if let self, self.shared.now.isOn { self.tell(0, 0, false, [], "модель не открылась") } }
            }
            shared.tune(voice.rate)
            Self.prepare(voice, script, shared)
        }
        clock = Task { [weak self] in
            while !Task.isCancelled, let self {
                let isPlaying = player.isSounding && player.id == id
                step(isPlaying)
                try? await Task.sleep(for: .milliseconds(isPlaying ? 30 : 150))
            }
        }
    }

    private nonisolated static func prepare(_ voice: Voice, _ script: Script, _ shared: Shared) {
        while case let now = shared.now, now.isOn {
            guard let task = script.task(at: now.position, isSparing: now.isAway) else {
                Thread.sleep(forTimeInterval: 0.15)
                continue
            }
            let from = ProcessInfo.processInfo.systemUptime
            let sound = autoreleasepool { voice.say(task) }
            let spent = ProcessInfo.processInfo.systemUptime - from
            script.keep(task, sound, rate: Double(voice.rate), spent: spent)
            // Свёрнутому приложению нельзя занимать процессор подолгу. Срочную фразу всё же не задерживаем.
            if now.isAway, script.supply(at: now.position) > 10 { Thread.sleep(forTimeInterval: spent * 2) }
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
        if isPlaying, speaker == nil, let speech = script.due(at: now) { speaker = Speaker(speech, rate: shared.now.rate) }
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
