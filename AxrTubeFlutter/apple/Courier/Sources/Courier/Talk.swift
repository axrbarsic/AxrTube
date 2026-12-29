import CryptoKit
import Foundation

/// Кто звонит. Пропуск выдаёт принимающий, когда человек один раз разрешил принимать от этого устройства.
struct Hello: Codable, Sendable {
    let id: String
    let name: String
    var pass: String?
}

struct Start: Codable, Sendable { let index: Int; let from: Int64 }
struct Got: Codable, Sendable { let bytes: Int64 }
struct Refusal: Codable, Sendable { let text: String; let isFinal: Bool }
struct Welcome: Codable, Sendable { let pass: String }

func read<T: Decodable>(_ kind: T.Type, _ data: Data) throws -> T {
    do { return try JSONDecoder().decode(kind, from: data) } catch { throw Trouble("Непонятный ответ другого устройства", isFinal: true) }
}

/// Отправка одной посылки. Что уже дошло, говорит принимающий, поэтому после обрыва всё просто повторяется с начала
/// разговора, а не с начала посылки.
struct Sending {
    let line: Line
    let me: Hello
    let chosen: [URL]
    let id: String
    /// Ждём, пока на том устройстве разрешат.
    var onWait: @Sendable () async -> Void = {}
    var onPass: @Sendable (String) async -> Void = { _ in }
    var onCargo: @Sendable (Cargo) async -> Void = { _ in }
    var onProgress: @Sendable (Int64) async -> Void = { _ in }

    private static let rounds = 4

    func run() async throws {
        let source = try Source(id: id, chosen), cargo = source.cargo
        await onCargo(cargo)
        try await line.open()
        try await line.say(.hello, me)
        try await line.say(.offer, cargo)
        try await line.flush()

        let (answers, answer) = AsyncThrowingStream<[Need]?, any Error>.makeStream()
        let ear = Task {
            do {
                while true {
                    let (kind, body) = try await line.hear()
                    switch kind {
                    case .wait: await onWait()
                    case .hello: await onPass(try read(Welcome.self, body).pass)
                    case .got: await onProgress(try read(Got.self, body).bytes)
                    case .need: answer.yield(try read([Need].self, body))
                    case .finished: answer.yield(nil); return answer.finish()
                    case .fail:
                        let refusal = try read(Refusal.self, body)
                        throw Trouble(refusal.text, isFinal: refusal.isFinal)
                    default: throw Trouble("Непонятный ответ другого устройства", isFinal: true)
                    }
                }
            } catch {
                answer.finish(throwing: error)
                await line.close(error as? Trouble ?? .lost)
            }
        }
        defer { ear.cancel() }
        var round = 0
        for try await needs in answers {
            guard let needs else { return await onProgress(cargo.size) }
            round += 1
            guard round <= Self.rounds else { throw Trouble("Файлы меняются на ходу. Повторите, когда их перестанут трогать") }
            for need in needs {
                guard cargo.items.indices.contains(need.index) else { throw Trouble.lost }
                try await send(cargo.items[need.index], need, from: source)
            }
            try await line.say(.all)
            try await line.flush()
        }
        throw Trouble.lost
    }

    private func send(_ item: Item, _ need: Need, from source: Source) async throws {
        let place = source.place(of: item)
        guard let file = try? FileHandle(forReadingFrom: place) else { throw Self.changed }
        defer { try? file.close() }
        var from: Int64 = 0, print = SHA256()
        // Начало могло быть от прежнего содержимого: сверяем, прежде чем дописывать.
        if need.from > 0, need.from <= item.size, let mine = try? Prints.of(place, upTo: need.from), mine.text == need.print {
            (from, print) = (need.from, mine)
        }
        try file.seek(toOffset: UInt64(from))
        try await line.say(.file, Start(index: need.index, from: from))
        var packing = Packing(item), left = item.size - from
        while left > 0 {
            try Task.checkCancellation()
            guard let data = try file.read(upToCount: Int(min(left, Int64(Line.piece)))), !data.isEmpty else { throw Self.changed }
            print.update(data: data)
            left -= Int64(data.count)
            if let small = packing.pack(data) {
                var body = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
                body.append(small)
                try await line.say(.packed, body)
            } else {
                try await line.say(.data, data)
            }
        }
        try await line.say(.end, Data(print.text.utf8))
    }

    /// Следующая попытка составит список заново.
    private static let changed = Trouble("Файл изменился или пропал, пока шла передача")
}

/// Приём одной посылки.
struct Receiving {
    /// Место, которое должно остаться устройству.
    static let spare: Int64 = 500 << 20

    let line: Line
    let inbox: URL, target: URL
    /// Пускаем ли это устройство; `nil` — человек отказал.
    let onHello: @Sendable (Hello, _ wait: @Sendable () async -> Void) async -> String?
    /// Прежний разговор об этой же посылке должен закончиться: двое в один файл не пишут.
    var onClaim: @Sendable (String) async -> Void = { _ in }
    var isDone: @Sendable (String) async -> Bool = { _ in false }
    var freeSpace: @Sendable (URL) -> Int64 = Receiving.room
    /// Как часто рассказывать, сколько принято.
    var every: TimeInterval = 0.3
    var onCargo: @Sendable (Hello, Cargo) async -> Void = { _, _ in }
    var onProgress: @Sendable (String, Int64) async -> Void = { _, _ in }

    static let room: @Sendable (URL) -> Int64 = { url in
        #if os(iOS)
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        return (try? url.resourceValues(forKeys: [key]))?.volumeAvailableCapacityForImportantUsage ?? 0
        #else
        return Int64((try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0)
        #endif
    }

    func run() async throws -> [URL] {
        do {
            return try await talk()
        } catch {
            let why = error as? Trouble ?? Inbox.words(error)
            // Отправитель должен узнать причину, а не гадать об обрыве.
            if why != .lost { await line.finish(.fail, Refusal(text: why.text, isFinal: why.isFinal)) }
            await line.close(why)
            throw why
        }
    }

    private func talk() async throws -> [URL] {
        try await line.open()
        let (first, who) = try await line.hear()
        guard first == .hello else { throw Trouble.lost }
        let hello = try read(Hello.self, who)
        let (second, list) = try await line.hear()
        guard second == .offer else { throw Trouble.lost }
        let cargo = try read(Cargo.self, list)
        guard cargo.isSafe else { throw Trouble("В посылке недопустимые имена файлов", isFinal: true) }
        if await isDone(cargo.id) { await line.finish(.finished, Got(bytes: cargo.size)); return [] }
        guard let pass = await onHello(hello, { try? await line.say(.wait); try? await line.flush() }) else {
            throw Trouble("На другом устройстве отказались принять", isFinal: true)
        }
        await onClaim(cargo.id)
        try await line.say(.hello, Welcome(pass: pass))
        await onCargo(hello, cargo)
        let store = try Inbox(cargo, in: inbox, target: target)
        defer { try? store.close() }
        var got = store.ready()
        guard freeSpace(inbox) - (cargo.size - got) > Self.spare else {
            throw Trouble("Не хватает места на принимающем устройстве", isFinal: true)
        }
        try await tell(cargo.id, got)
        var needs = try store.needs(), toldAt = Date()
        while !needs.isEmpty {
            try await line.say(.need, needs)
            try await line.flush()
            hearing: while true {
                let (kind, body) = try await line.hear()
                switch kind {
                case .file:
                    let start = try read(Start.self, body)
                    // Отправитель начал раньше, чем мы просили: наше начало было от прежнего файла.
                    if let need = needs.first(where: { $0.index == start.index }), start.from < need.from { got -= need.from - start.from }
                    try store.begin(start.index, from: start.from)
                case .data:
                    try store.add(body)
                    got += Int64(body.count)
                case .packed:
                    guard let whole = Packing.unpack(body) else { throw Trouble("Данные пришли повреждёнными") }
                    try store.add(whole)
                    got += Int64(whole.count)
                case .end: try store.end(String(decoding: body, as: UTF8.self))
                case .all: break hearing
                default: throw Trouble.lost
                }
                if Date().timeIntervalSince(toldAt) > every {
                    toldAt = Date()
                    try await tell(cargo.id, got)
                }
            }
            needs = try store.needs()
            got = store.ready()
        }
        let ready = try store.deliver()
        await onProgress(cargo.id, cargo.size)
        await line.finish(.finished, Got(bytes: cargo.size))
        return ready
    }

    private func tell(_ id: String, _ bytes: Int64) async throws {
        await onProgress(id, bytes)
        try await line.say(.got, Got(bytes: bytes))
        try await line.flush()
    }
}
