import Foundation
import Network
@testable import Courier

/// Две стороны на одном компьютере, соединённые настоящим шифрованным соединением.
final class Rig: @unchecked Sendable {
    let root = FileManager.default.temporaryDirectory.appending(path: "courier-\(UUID().uuidString)")
    var from: URL { root.appending(path: "from") }
    var inbox: URL { root.appending(path: "inbox") }
    var target: URL { root.appending(path: "target") }
    let id = UUID().uuidString
    var progress: [Int64] = []
    var welcomes: String? = "pass"
    var room: Int64 = 1 << 50
    private let lock = NSLock()

    init() throws {
        for folder in [from, inbox, target] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func write(_ path: String, _ data: Data) throws -> URL {
        let place = from.appending(path: path)
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: place)
        return place
    }

    func read(_ path: String) -> Data? { try? Data(contentsOf: target.appending(path: path)) }

    func inboxIsEmpty() -> Bool { ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? ["?"]).isEmpty }

    static func noise(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator(), data = Data(capacity: count + 8)
        while data.count < count { withUnsafeBytes(of: generator.next()) { data.append(contentsOf: $0) } }
        return data.prefix(count)
    }

    /// Одна попытка передачи. [cutAt] рвёт связь, когда принято столько байт.
    func pass(_ chosen: [URL], cutAt: Int64? = nil, word: String = "ключ", other: String? = nil) async -> (sent: Trouble?, got: Result<[URL], Trouble>) {
        let listener = try! NWListener(using: Secret.road(), on: .any)
        let (links, link) = AsyncStream<NWConnection>.makeStream()
        listener.newConnectionHandler = { link.yield($0) }
        let (ports, port) = AsyncStream<NWEndpoint.Port>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { port.yield(listener.port!) } }
        listener.start(queue: .global())
        defer { listener.cancel() }
        let at = await ports.first { _ in true }!
        let line = Line(NWConnection(host: "127.0.0.1", port: at, using: Secret.road()), Secret(other ?? word), isCaller: true, patience: 6)
        let sending = Sending(line: line, me: Hello(id: "a", name: "iPhone"), chosen: chosen, id: id)
        async let sent: Trouble? = {
            do { try await sending.run(); return nil } catch { await line.close(); return error as? Trouble ?? Trouble("\(error)") }
        }()
        let far = Line(await links.first { _ in true }!, Secret(word), isCaller: false, patience: 6)
        var receiving = Receiving(line: far, inbox: inbox, target: target, onHello: { [welcomes] _, _ in welcomes })
        receiving.freeSpace = { [room] _ in room }
        if cutAt != nil { receiving.every = 0 }
        receiving.onProgress = { [weak self] _, bytes in
            self?.lock.withLock { self?.progress.append(bytes) }
            if let cutAt, bytes >= cutAt { await far.close() }
        }
        do {
            let ready = try await receiving.run()
            return (await sent, .success(ready))
        } catch {
            return (await sent, .failure(error as! Trouble))
        }
    }
}
