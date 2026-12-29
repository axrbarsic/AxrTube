import Foundation
import Network

/// Беда, которую показывают человеку словами.
public struct Trouble: Error, Equatable, Sendable {
    public let text: String
    /// Само не пройдёт: повторять без человека незачем.
    public let isFinal: Bool

    init(_ text: String, isFinal: Bool = false) { (self.text, self.isFinal) = (text, isFinal) }

    static let lost = Trouble("Связь прервалась")
}

/// Разговор двух устройств: сообщения вида «род, длина, содержимое». Род и порядок те же на всех системах.
actor Line {
    enum Kind: UInt8 {
        case hello = 1, offer, need, file, data, packed, end, all, got, finished, fail, beat, wait
    }

    static let piece = 512 * 1024
    private static let most = 64 << 20, inFlight = 6
    /// Молчит дольше — связи нет, даже если система этого ещё не заметила.
    private let patience: TimeInterval

    private let link: NWConnection
    private var buffer = Data(), queue: [Data] = [], flying = 0
    private var heard = Data(), at = 0
    private var trouble: Trouble?
    private var opening: CheckedContinuation<Void, any Error>?, writers: [CheckedContinuation<Void, any Error>] = []
    private var reader: CheckedContinuation<Data, any Error>?
    private var pulse: Task<Void, Never>?
    private var heardAt = Date(), saidAt = Date()

    init(_ link: NWConnection, patience: TimeInterval = 15) { (self.link, self.patience) = (link, patience) }

    func open() async throws {
        link.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            Task { await self.changed(state) }
        }
        let deadline = Task { [weak self, patience] in
            try await Task.sleep(for: .seconds(patience))
            await self?.isLate()
        }
        defer { deadline.cancel() }
        try await withCheckedThrowingContinuation { opening = $0; link.start(queue: .global(qos: .userInitiated)) }
        heardAt = Date()
        pulse = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                await self.beat()
            }
        }
    }

    private func isLate() { if opening != nil { close(.lost) } }

    private func changed(_ state: NWConnection.State) {
        switch state {
        case .ready: opening?.resume(); opening = nil
        case .failed, .cancelled: close(.lost)
        default: break
        }
    }

    func close(_ why: Trouble = .lost) {
        guard trouble == nil else { return }
        trouble = why
        pulse?.cancel()
        link.cancel()
        opening?.resume(throwing: why); opening = nil
        reader?.resume(throwing: why); reader = nil
        writers.forEach { $0.resume(throwing: why) }
        writers = []
        queue = []
    }

    private func beat() {
        // Пока мы сами не слушаем (ждём ответа человека, сверяем начатое), молчание ничего не значит.
        if reader != nil, Date().timeIntervalSince(heardAt) > patience { return close(.lost) }
        guard Date().timeIntervalSince(saidAt) > 2, queue.isEmpty else { return }
        add(.beat, Data())
        push()
    }

    // MARK: Говорим

    private func add(_ kind: Kind, _ body: Data) {
        buffer.append(kind.rawValue)
        withUnsafeBytes(of: UInt32(body.count).bigEndian) { buffer.append(contentsOf: $0) }
        buffer.append(body)
        saidAt = Date()
    }

    /// Мелочь копится и уходит вместе: тысяча маленьких файлов идёт сплошным потоком.
    func say(_ kind: Kind, _ body: Data = Data()) async throws {
        if let trouble { throw trouble }
        add(kind, body)
        if buffer.count >= Self.piece { try await flush() }
    }

    func say(_ kind: Kind, _ thing: some Encodable) async throws { try await say(kind, JSONEncoder().encode(thing)) }

    func flush() async throws {
        if let trouble { throw trouble }
        push()
        // Ждём, пока сеть заберёт накопленное, чтобы не держать в памяти весь файл.
        if !queue.isEmpty { try await withCheckedThrowingContinuation { writers.append($0) } }
    }

    private func push() {
        if !buffer.isEmpty { queue.append(buffer); buffer = Data() }
        while flying < Self.inFlight, !queue.isEmpty {
            flying += 1
            link.send(content: queue.removeFirst(), completion: .contentProcessed { [weak self] problem in
                guard let self else { return }
                Task { await self.sent(problem) }
            })
        }
        guard queue.isEmpty else { return }
        writers.forEach { $0.resume() }
        writers = []
    }

    private func sent(_ problem: NWError?) {
        flying -= 1
        if problem != nil { return close(.lost) }
        saidAt = Date()
        push()
    }

    /// Сказать последнее и дождаться, пока оно уйдёт.
    func finish(_ kind: Kind, _ thing: some Encodable) async {
        try? await say(kind, thing)
        try? await flush()
        for _ in 0..<100 where flying > 0 && trouble == nil { try? await Task.sleep(for: .milliseconds(20)) }
    }

    // MARK: Слушаем

    func hear() async throws -> (Kind, Data) {
        while true {
            let head = try await take(5)
            let size = head.dropFirst().reduce(0) { $0 << 8 | Int($1) }
            guard let kind = Kind(rawValue: head[head.startIndex]), size <= Self.most else {
                close(Trouble("Версии AxrTube на устройствах разные. Обновите обе", isFinal: true))
                throw trouble!
            }
            let body = size == 0 ? Data() : try await take(size)
            if kind != .beat { return (kind, body) }
        }
    }

    private func take(_ count: Int) async throws -> Data {
        while heard.count - at < count {
            if at > 0 { heard.removeSubrange(heard.startIndex..<heard.startIndex + at); at = 0 }
            heard.append(try await more())
            heardAt = Date()
        }
        defer { at += count }
        return Data(heard[heard.startIndex + at..<heard.startIndex + at + count])
    }

    private func more() async throws -> Data {
        if let trouble { throw trouble }
        return try await withCheckedThrowingContinuation { next in
            reader = next
            heardAt = Date()
            link.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isOver, problem in
                guard let self else { return }
                Task { await self.came(data, isOver: isOver || problem != nil) }
            }
        }
    }

    private func came(_ data: Data?, isOver: Bool) {
        guard let next = reader else { return }
        if let data, !data.isEmpty { reader = nil; return next.resume(returning: data) }
        if isOver { return close(.lost) }
        reader = nil
        next.resume(returning: Data())
    }
}
