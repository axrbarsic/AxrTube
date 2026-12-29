import Foundation
import Network

/// Курьер: находит свои устройства, отправляет, принимает и сам продолжает прерванное.
@MainActor
public final class Courier {
    public struct Question: Equatable, Sendable { public let peer: Peer }

    public private(set) var problem: String?
    /// Для журнала: на каком шаге связь по Bluetooth.
    public var airStep: String? { air?.step }
    public private(set) var question: Question?
    public var onChange: () -> Void = {}
    /// Пришло целиком.
    public var onArrival: (Parcel) -> Void = { _ in }
    public var peers: [Peer] {
        var all = radio?.peers.mapValues(\.peer) ?? [:]
        if let near = air?.near?.peer { all[near.id] = near }
        return all.values.sorted { $0.name < $1.name }
    }
    public var parcels: [Parcel] { ledger.parcels }
    public var isMoving: Bool { ledger.parcels.contains { $0.stage == .moving } }

    private let home: URL, target: URL, name: String
    private var ledger: Ledger { didSet { onChange() } }
    private var file: URL { home.appending(path: "ledger.json") }
    private var inbox: URL { home.appending(path: "inbox") }
    private var radio: Radio?, air: Air?, secret: Secret?, word: String?
    private var sessions: [String: (line: Line, task: Task<Void, Never>)] = [:]
    private var arrivals: [String: Line] = [:]
    private var tries: [String: (count: Int, next: Date)] = [:]
    /// К кому сеть не пускает: сразу звоним по Bluetooth.
    private var closed = Set<String>()
    private var answer: CheckedContinuation<Bool, Never>?
    private var clock: Task<Void, Never>?

    private let hasAir: Bool, shortcut: Shortcut?

    /// [hasAir] — искать и по Bluetooth. [join] — войти в сеть Wi-Fi, которую откроет телефон Android.
    public init(home: URL, target: URL, name: String, hasAir: Bool = false, join: ((_ name: String, _ secret: String, _ isIn: @escaping () async -> Bool) async throws -> Void)? = nil) {
        shortcut = join.map { Shortcut($0) }
        (self.home, self.target, self.name, self.hasAir) = (home, target, name, hasAir)
        ledger = Ledger.load(home.appending(path: "ledger.json"))
        // Своё имя в сети помним с первого запуска.
        ledger.save(home.appending(path: "ledger.json"))
    }

    // MARK: Сеть

    /// Начать или продолжить. С другим ключом всё начинается заново, `nil` — в аккаунт не вошли.
    public func start(word: String?) {
        if word == self.word, radio != nil { return }
        stop()
        self.word = word
        guard let word else { return }
        let secret = Secret(word), radio = Radio(me: ledger.me, name: name, secret: secret)
        (self.secret, self.radio) = (secret, radio)
        radio.onPeers = { [weak self] in self?.met() }
        radio.onCall = { [weak self] in self?.receive($0) }
        radio.onProblem = { [weak self] in
            guard self?.problem != $0 else { return }
            self?.problem = $0
            self?.onChange()
        }
        radio.start()
        if hasAir {
            let air = Air(me: Peer(id: ledger.me, name: name), secret: secret)
            self.air = air
            air.door = { [weak radio] in radio?.port }
            air.onChange = { [weak self] in self?.met() }
            shortcut?.door = air.door
            shortcut?.tell = { [weak air] in air?.tell($0, $1) ?? false }
            shortcut?.onChange = { [weak self] in self?.met() }
            air.onRoad = { [weak self] in self?.shortcut?.remind() }
            air.onNote = { [weak self, weak air] word, text in
                guard let shortcut = self?.shortcut else { _ = word == "N" && air?.tell("X", "Это устройство в сеть телефона не входит") ?? false; return }
                shortcut.heard(word, text)
            }
            air.onStep = { [weak self] in self?.onChange() }
            air.start()
        }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.kick()
            }
        }
    }

    /// Устройство появилось: ждать больше нечего.
    private func met() {
        tries = [:]
        onChange()
        kick()
    }

    public func stop() {
        clock?.cancel()
        radio?.stop()
        air?.stop()
        (radio, air, closed) = (nil, nil, [])
        for session in sessions.values { Task { await session.line.close() } }
        for line in arrivals.values { Task { await line.close() } }
        onChange()
    }

    /// Приложение вернулось на экран: пока оно спало, система закрыла соединения.
    public func wake() {
        // Человек ходил в «Настройки» выбрать сеть телефона.
        guard !isMoving, shortcut?.isJoining != true else { return }
        let word = word
        stop()
        start(word: word)
    }

    // MARK: Просьбы человека

    /// Где принятое лежит сейчас: после обновления приложения iPhone переселяет его папку, и прежний путь неверен.
    public func places(_ id: String) -> [URL] {
        let places = ledger.parcels.first { $0.id == id }?.places ?? []
        return places.map { FileManager.default.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : target.appending(path: ($0 as NSString).lastPathComponent) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// [isCopy] — файл сделан ради отправки, потом его можно убрать.
    @discardableResult
    public func send(_ chosen: [URL], to peer: Peer, isCopy: Bool = false) throws -> String {
        var parcel = Parcel(id: UUID().uuidString, isMine: true, peer: peer.id, peerName: peer.name, title: Self.title(chosen))
        parcel.marks = try chosen.map(Marks.make)
        parcel.isCopy = isCopy ? true : nil
        parcel.isBig = Self.isBig(chosen)
        shortcut?.forgive()
        ledger.parcels.insert(parcel, at: 0)
        ledger.save(file)
        kick()
        return parcel.id
    }

    private static func title(_ chosen: [URL]) -> String {
        chosen.count == 1 ? chosen[0].lastPathComponent : "\(chosen.first?.lastPathComponent ?? "") и ещё \(chosen.count - 1)"
    }

    private static func isBig(_ chosen: [URL]) -> Bool {
        var size = 0
        for url in chosen {
            let about = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if about?.isDirectory == true { return true }
            size += about?.fileSize ?? 0
        }
        return size > 10_000_000
    }

    public func retry(_ id: String) {
        shortcut?.forgive()
        change(id) { ($0.stage, $0.problem) = (.waiting, nil) }
        tries[id] = nil
        kick()
    }

    /// Убрать из списка, а начатое остановить. Принятые файлы остаются.
    public func forget(_ id: String) {
        guard let parcel = ledger.parcels.first(where: { $0.id == id }) else { return }
        ledger.parcels.removeAll { $0.id == id }
        ledger.save(file)
        if let session = sessions[id] { session.task.cancel(); Task { await session.line.finish(.fail, Refusal(text: "Отправку отменили", isFinal: true)); await session.line.close() } }
        if let line = arrivals[id] { Task { await line.finish(.fail, Refusal(text: "На другом устройстве отменили", isFinal: true)); await line.close() } }
        if !parcel.isMine, parcel.stage != .done {
            let inbox = inbox
            Task { await freed(id); Inbox.discard(id, in: inbox) }
        }
        sweep(parcel)
    }

    public func answer(_ isWelcome: Bool) {
        question = nil
        answer?.resume(returning: isWelcome)
        answer = nil
        onChange()
    }

    // MARK: Отправка

    private func kick() {
        guard let radio, let secret else { return }
        var busy = Set(ledger.parcels.filter { sessions[$0.id] != nil }.map(\.peer))
        for parcel in ledger.parcels.reversed() where parcel.isMine && parcel.stage == .waiting && !busy.contains(parcel.peer) {
            let near = air?.near.flatMap { $0.peer.id == parcel.peer ? $0.place : nil }, wide = radio.peers[parcel.peer]?.place
            let isAir = near != nil && (wide == nil || closed.contains(parcel.peer))
            var fast: NWEndpoint?
            if isAir, parcel.isBig == true, sessions[parcel.id] == nil, let shortcut {
                fast = shortcut.place
                if fast == nil, shortcut.ask() {
                    change(parcel.id) { $0.problem = "Готовлю прямой Wi-Fi" }
                    continue
                }
            }
            guard let place = fast ?? (isAir ? near : wide), sessions[parcel.id] == nil, (tries[parcel.id]?.next ?? .distantPast) <= Date() else { continue }
            busy.insert(parcel.peer)
            // Есть и другая дорога: у закрытой двери долго не стоим.
            deliver(parcel, Line(NWConnection(to: place, using: Secret.road()), secret, isCaller: true, meeting: near != nil && !isAir ? 4 : nil))
        }
    }

    private func deliver(_ parcel: Parcel, _ line: Line) {
        let id = parcel.id, peer = parcel.peer, me = Hello(id: ledger.me, name: name, pass: ledger.held[peer])
        let task = Task.detached(priority: .userInitiated) { [self] in
            var trouble: Trouble?
            do {
                let chosen = try Marks.open(parcel.marks ?? [])
                defer { chosen.forEach { $0.stopAccessingSecurityScopedResource() } }
                var sending = Sending(line: line, me: me, chosen: chosen, id: id)
                sending.onWait = { await self.change(id) { $0.stage = .asking } }
                sending.onPass = { pass in await self.hold(pass, from: peer) }
                sending.onCargo = { cargo in await self.change(id) { ($0.files, $0.size) = (cargo.items.count, cargo.size) } }
                sending.onProgress = { bytes in await self.change(id) { ($0.stage, $0.done, $0.problem) = (.moving, bytes, nil) } }
                try await sending.run()
            } catch {
                trouble = error as? Trouble ?? Trouble("Файл не читается: \(error.localizedDescription)", isFinal: true)
            }
            await line.close()
            await self.ended(id, trouble)
        }
        sessions[id] = (line, task)
    }

    private func ended(_ id: String, _ trouble: Trouble?) {
        sessions[id] = nil
        guard let parcel = ledger.parcels.first(where: { $0.id == id }) else { return }
        if let trouble {
            let count = (tries[id]?.count ?? 0) + 1
            if parcel.isBig == true { shortcut?.lose() }
            if air?.near?.peer.id == parcel.peer, parcel.stage == .waiting { closed.insert(parcel.peer) }
            tries[id] = (count, Date().addingTimeInterval(min(15, pow(2, Double(count - 1)))))
            change(id) { ($0.stage, $0.problem) = trouble.isFinal ? (.stuck, trouble.text) : (.waiting, count > 1 ? trouble.text : nil) }
        } else {
            tries[id] = nil
            change(id) { ($0.stage, $0.done, $0.problem, $0.at) = (.done, $0.size, nil, Date()) }
            sweep(parcel)
        }
        ledger.trim()
        ledger.save(file)
        kick()
    }

    private func sweep(_ parcel: Parcel) {
        guard parcel.isCopy == true, let urls = try? Marks.open(parcel.marks ?? []) else { return }
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func hold(_ pass: String, from peer: String) {
        guard ledger.held[peer] != pass else { return }
        ledger.held[peer] = pass
        ledger.save(file)
    }

    private func change(_ id: String, _ how: (inout Parcel) -> Void) {
        guard let index = ledger.parcels.firstIndex(where: { $0.id == id }) else { return }
        var parcel = ledger.parcels[index]
        how(&parcel)
        if parcel != ledger.parcels[index] { ledger.parcels[index] = parcel }
    }

    // MARK: Приём

    private func receive(_ link: NWConnection) {
        guard let secret else { return link.cancel() }
        let line = Line(link, secret, isCaller: false), inbox = inbox, target = target
        Task.detached(priority: .userInitiated) { [self] in
            let known = Known()
            var receiving = Receiving(line: line, inbox: inbox, target: target) { hello, wait in await self.admit(hello, wait) }
            receiving.isDone = { id in await self.ledger.received.contains(id) }
            receiving.onClaim = { id in
                known.id = id
                await self.claim(id, line)
            }
            receiving.onCargo = { hello, cargo in await self.expect(hello, cargo) }
            receiving.onProgress = { id, bytes in await self.change(id) { ($0.stage, $0.done, $0.problem) = (.moving, bytes, nil) } }
            var ready: [URL] = [], trouble: Trouble?
            do { ready = try await receiving.run() } catch { trouble = error as? Trouble ?? .lost }
            if let id = known.id { await self.arrived(id, line, ready, trouble) }
        }
    }

    private final class Known: @unchecked Sendable { var id: String? }

    /// Своё устройство с пропуском проходит сразу, новое человек пускает один раз.
    private func admit(_ hello: Hello, _ wait: @Sendable () async -> Void) async -> String? {
        if let pass = hello.pass, ledger.given[hello.id] == pass { return pass }
        await wait()
        while question != nil { try? await Task.sleep(for: .milliseconds(300)) }
        question = Question(peer: Peer(id: hello.id, name: hello.name))
        onChange()
        guard await withCheckedContinuation({ answer = $0 }) else { return nil }
        let pass = UUID().uuidString + UUID().uuidString
        ledger.given[hello.id] = pass
        ledger.save(file)
        return pass
    }

    private func claim(_ id: String, _ line: Line) async {
        if let old = arrivals[id] { await old.close() }
        await freed(id)
        arrivals[id] = line
    }

    private func freed(_ id: String) async {
        for _ in 0..<100 where arrivals[id] != nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func expect(_ hello: Hello, _ cargo: Cargo) {
        if !ledger.parcels.contains(where: { $0.id == cargo.id }) {
            ledger.parcels.insert(Parcel(id: cargo.id, isMine: false, peer: hello.id, peerName: hello.name, title: cargo.title), at: 0)
        }
        change(cargo.id) { ($0.title, $0.files, $0.size, $0.problem) = (cargo.title, cargo.items.count, cargo.size, nil) }
        ledger.save(file)
    }

    private func arrived(_ id: String, _ line: Line, _ ready: [URL], _ trouble: Trouble?) {
        if arrivals[id] === line { arrivals[id] = nil }
        if let trouble {
            change(id) { ($0.stage, $0.problem) = trouble.isFinal ? (.stuck, trouble.text) : (.waiting, nil) }
        } else {
            ledger.received.append(id)
            change(id) { ($0.stage, $0.done, $0.places, $0.at) = (.done, $0.size, ready.map(\.path), Date()) }
            if let parcel = ledger.parcels.first(where: { $0.id == id }) { onArrival(parcel) }
        }
        ledger.trim()
        ledger.save(file)
    }
}
