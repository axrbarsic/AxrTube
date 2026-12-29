import Foundation
import Network

/// Одна дорога по Bluetooth, на обоих концах одинаковая (`AirTalk.kt`). Сначала стороны называют себя, потом дорога ждёт.
/// Звонящий говорит «C», ему отвечают «K», и дальше идут байты обычного зашифрованного разговора. До звонка можно обменяться записками (`Shortcut`). Кончился — кончилась и дорога.
@MainActor
final class AirTalk: NSObject {
    struct Card: Codable { var id, name, tag: String }

    private enum Stage { case meeting, idle, calling(NWConnection), moving(NWConnection), over }

    private static let notes = Set("nNJX".utf8)
    private static let call = UInt8(ascii: "C"), welcome = UInt8(ascii: "K")

    private let input: InputStream, output: OutputStream, secret: Secret
    private var stage = Stage.meeting
    private var heard = Data(), waiting = Data(), afterSaid: (() -> Void)?
    private var isPaused = false, hasMore = false

    /// Дверь, в которую стучат по сети: звонок по Bluetooth приходит туда же.
    var door: () -> NWEndpoint.Port? = { nil }
    var onPeer: (Peer) -> Void = { _ in }
    var onNote: (_ word: Character, _ text: String) -> Void = { _, _ in }
    var onEnd: (_ isStrange: Bool) -> Void = { _ in }

    init(_ input: InputStream, _ output: OutputStream, me: Peer, _ secret: Secret) {
        (self.input, self.output, self.secret) = (input, output, secret)
        super.init()
        for stream in [input, output] as [Stream] {
            stream.delegate = self
            stream.schedule(in: .main, forMode: .common)
            stream.open()
        }
        let card = (try? JSONEncoder().encode(Card(id: me.id, name: me.name, tag: secret.tag(me.id)))) ?? Data()
        say(withUnsafeBytes(of: UInt16(card.count).bigEndian) { Data($0) } + card)
    }

    var isIdle: Bool { if case .idle = stage { true } else { false } }

    /// Пустить по дороге наш разговор. `false` — по ней уже идёт другой.
    func call(_ link: NWConnection) -> Bool {
        guard isIdle else { return false }
        stage = .calling(link)
        say(Data([Self.call]))
        return true
    }

    /// `false` — дорога занята разговором.
    func tell(_ word: Character, _ text: String) -> Bool {
        guard isIdle, let sign = word.asciiValue else { return false }
        let note = secret.wrap(text)
        say(Data([sign, UInt8(note.count >> 8), UInt8(note.count & 255)]) + note)
        return true
    }

    func end(isStrange: Bool = false) {
        if case .over = stage { return }
        if case .calling(let link) = stage { link.cancel() }
        // Последние пришедшие слова ещё в пути к разговору: закрываем вслед за ними.
        if case .moving(let link) = stage {
            link.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
            Task { try? await Task.sleep(for: .seconds(1)); link.cancel() }
        }
        stage = .over
        for stream in [input, output] as [Stream] {
            stream.delegate = nil
            stream.close()
            stream.remove(from: .main, forMode: .common)
        }
        onEnd(isStrange)
    }

    // MARK: Говорим

    private func say(_ data: Data, then: (() -> Void)? = nil) {
        waiting.append(data)
        afterSaid = then
        push()
    }

    private func push() {
        while !waiting.isEmpty, output.hasSpaceAvailable {
            let count = waiting.withUnsafeBytes { output.write($0.bindMemory(to: UInt8.self).baseAddress!, maxLength: min($0.count, 1 << 14)) }
            if count < 0 { return end() }
            if count == 0 { return }
            waiting = Data(waiting.dropFirst(count))
        }
        guard waiting.isEmpty, let then = afterSaid else { return }
        afterSaid = nil
        then()
    }

    /// Следующее берём, только когда ушло прежнее: память не копится.
    private func pump(_ link: NWConnection) {
        link.receive(minimumIncompleteLength: 1, maximumLength: 1 << 14) { [weak self] data, _, isOver, problem in
            MainActor.assumeIsolated {
                let isLast = isOver || problem != nil
                let next: () -> Void = {
                    guard isLast else { self?.pump(link); return }
                    // Bluetooth ещё везёт последние слова.
                    Task { try? await Task.sleep(for: .milliseconds(1500)); self?.end() }
                }
                if let data, !data.isEmpty { self?.say(data, then: next) } else { next() }
            }
        }
    }

    // MARK: Слушаем

    private func pull() {
        guard hasMore, !isPaused else { return }
        hasMore = false
        var piece = [UInt8](repeating: 0, count: 1 << 16)
        let count = input.read(&piece, maxLength: piece.count)
        guard count > 0 else { return end() }
        heard.append(contentsOf: piece[..<count])
        chew()
    }

    private func chew() {
        switch stage {
        case .meeting:
            guard heard.count >= 2 else { return }
            let size = heard.prefix(2).reduce(0) { $0 << 8 | Int($1) }
            guard size <= 1024 else { return end(isStrange: true) }
            guard heard.count >= 2 + size else { return }
            let card = try? JSONDecoder().decode(Card.self, from: heard.dropFirst(2).prefix(size))
            heard = Data(heard.dropFirst(2 + size))
            guard let card, card.tag == secret.tag(card.id) else { return end(isStrange: true) }
            stage = .idle
            onPeer(Peer(id: card.id, name: card.name))
            chew()
        case .idle:
            if note() { return chew() }
            if hasNote { return }
            if let word = next() { word == Self.call ? take() : end() }
        case .calling(let link):
            if note() { return chew() }
            guard !hasNote, let word = next() else { return }
            if word == Self.welcome { return move(link) }
            // Позвали друг друга разом: уступаем мы, а свой звонок повторим потом.
            link.cancel()
            word == Self.call ? take() : end()
        case .moving(let link):
            guard !heard.isEmpty else { return }
            isPaused = true
            link.send(content: heard, completion: .contentProcessed { [weak self] problem in
                MainActor.assumeIsolated {
                    self?.isPaused = false
                    problem == nil ? self?.pull() : self?.end()
                }
            })
            heard = Data()
        case .over: break
        }
    }

    /// Записка начата, но пришла не вся.
    private var hasNote: Bool { heard.first.map(Self.notes.contains) ?? false }

    private func note() -> Bool {
        guard hasNote, heard.count >= 3 else { return false }
        let size = Int(heard[1]) << 8 | Int(heard[2])
        guard heard.count >= 3 + size else { return false }
        let word = Character(UnicodeScalar(heard[0])), text = secret.unwrap(heard.subdata(in: 3..<3 + size))
        heard = Data(heard.dropFirst(3 + size))
        if let text { onNote(word, text) }
        return true
    }

    private func next() -> UInt8? {
        guard let word = heard.first else { return nil }
        heard = Data(heard.dropFirst())
        return word
    }

    private func take() {
        guard let port = door() else { return end() }
        say(Data([Self.welcome]))
        move(NWConnection(host: "127.0.0.1", port: port, using: Secret.road()))
    }

    private func move(_ link: NWConnection) {
        stage = .moving(link)
        link.start(queue: .main)
        pump(link)
        chew()
    }
}

extension AirTalk: @preconcurrency StreamDelegate {
    func stream(_: Stream, handle event: Stream.Event) {
        switch event {
        case .hasBytesAvailable:
            hasMore = true
            pull()
        case .hasSpaceAvailable: push()
        case .endEncountered, .errorOccurred: end()
        default: break
        }
    }
}
