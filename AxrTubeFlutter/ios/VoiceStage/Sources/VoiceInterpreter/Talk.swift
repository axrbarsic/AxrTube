import AxrInterpreter
import Foundation
import VoiceScript

/// Что слушать: языки парами «код=модель», `people` — модель, различающая людей, или пусто.
public struct TalkOrder: Sendable {
    public let folder, languages, people: String
    public let patience: Int
    public let isQuiet, withoutNoise: Bool

    public init(folder: String, languages: String, people: String, patience: Int, isQuiet: Bool, withoutNoise: Bool) {
        (self.folder, self.languages, self.people) = (folder, languages, people)
        (self.patience, self.isQuiet, self.withoutNoise) = (patience, isQuiet, withoutNoise)
    }
}

public enum TalkNews: Sendable, Equatable {
    /// Микрофон включён; `people` — людей различаем.
    case listening(people: Bool)
    case lines(String)
    /// Громкость от нуля до единицы и сколько кусков звука потеряно.
    case level(Double, lost: Int)
    /// Больше не слушаем; `why` — почему, если сами не смогли.
    case over(why: String?)
}

/// Откуда идёт звук разговора, 16 кГц.
public protocol Mic: AnyObject, Sendable {
    /// Следующий кусок; `nil` — пока тихо.
    func next() -> [Float]?
    /// Ещё пишет или записанное не разобрано.
    var isAlive: Bool { get }
    var level: Float { get }
    var lost: Int { get }
    /// Телефон говорит сам: себя не слушаем.
    func mute(_ isMuted: Bool)
    /// Больше не пишет, но записанное ещё можно забрать.
    func finish()
    func close()
}

/// Живой разговор: TinyASR разбирает слова, blood-stt — кто их сказал. Слушает, пока не остановят.
public final class Talk: @unchecked Sendable {
    public typealias OpenMic = @Sendable (TalkOrder) throws -> any Mic

    private struct Trouble: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private let work = DispatchQueue(label: "axr.talk", qos: .userInitiated)
    private let lock = NSLock()
    private let tape = Tape(Ear.rate * 120)
    private let open: OpenMic
    private let news: @Sendable (TalkNews) -> Void
    private var turn = 0
    private var mic: (any Mic)?
    private var isMuted = false

    public init(mic: @escaping OpenMic, news: @escaping @Sendable (TalkNews) -> Void) { (open, self.news) = (mic, news) }

    public func start(_ order: TalkOrder) {
        let mine = lock.withLock {
            turn += 1
            mic?.finish()
            isMuted = false
            return turn
        }
        work.async { [self] in
            // Остановили, пока ждали очереди.
            guard isOn(mine) else { return news(.over(why: nil)) }
            do {
                try autoreleasepool { try listen(order, mine) }
                news(.over(why: nil))
            } catch {
                news(.over(why: error.localizedDescription))
            }
        }
    }

    private func isOn(_ mine: Int) -> Bool { lock.withLock { turn == mine } }

    private func listen(_ order: TalkOrder, _ mine: Int) throws {
        guard let talk = axr_talk_open(order.folder, order.languages, UInt32(order.patience), order.people) else {
            throw Trouble("распознавание не открылось")
        }
        defer { axr_talk_close(talk) }
        // Модели открываются не сразу: за это время человек мог передумать.
        guard isOn(mine) else { return }
        let source = try open(order)
        defer {
            lock.withLock { mic = nil }
            source.close()
        }
        lock.withLock {
            mic = source
            source.mute(isMuted)
        }
        tape.clear()
        news(.listening(people: axr_talk_people(talk)))
        var told = 0.0
        while source.isAlive {
            if !isOn(mine) { source.finish() }
            if let sound = source.next(), !sound.isEmpty {
                tape.add(sound)
                try say(axr_talk_hear(talk, sound, sound.count))
            }
            let now = ProcessInfo.processInfo.systemUptime
            if now - told > 0.09 {
                told = now
                news(.level(Double(source.level), lost: source.lost))
            }
        }
        try say(axr_talk_hear(talk, nil, 0))
    }

    private func say(_ answer: UnsafeMutablePointer<CChar>?) throws {
        guard let lines = Ear.text(answer) else { throw Trouble("сбой распознавания") }
        if !lines.isEmpty { news(.lines(lines)) }
    }

    public func mute(_ isMuted: Bool) {
        lock.withLock {
            self.isMuted = isMuted
            mic?.mute(isMuted)
        }
    }

    /// Сохраняет сказанное, миллисекунды от начала разговора. `false` — этого звука уже нет.
    public func keep(from: Int, to: Int, _ file: URL) -> Bool {
        guard let sound = tape.cut(from: from, to: to, rate: Ear.rate) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? sound.write(to: file, options: .atomic)) != nil
    }

    /// Дослушивает сказанное и отпускает микрофон.
    public func stop() {
        lock.withLock {
            turn += 1
            mic?.finish()
        }
    }
}
