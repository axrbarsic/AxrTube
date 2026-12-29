import Foundation
import Network
import Testing
@testable import Courier

/// Договориться по Bluetooth о прямом Wi-Fi (`ShortcutCrossTest.kt`); вместо Wi-Fi и Bluetooth обычные соединения.
struct ShortcutCrossTests {
    @MainActor
    @Test(.enabled(if: CrossTests.desk != nil)) func большоеИдётМимоBluetooth() async throws {
        let desk = CrossTests.desk!, file = desk.appending(path: "short.port"), listener = try NWListener(using: Secret.road(), on: .any)
        let (links, link) = AsyncStream<NWConnection>.makeStream()
        listener.newConnectionHandler = { link.yield($0) }
        listener.start(queue: .global())
        var text: String?
        for _ in 0..<600 where text == nil { text = try? String(contentsOf: file, encoding: .utf8); try await Task.sleep(for: .milliseconds(100)) }
        var input: InputStream?, output: OutputStream?
        Stream.getStreamsToHost(withName: "127.0.0.1", port: Int(try #require(text))!, inputStream: &input, outputStream: &output)
        let talk = AirTalk(input!, output!, me: Peer(id: "mac", name: "Mac"), Secret("дом"))
        var network = ""
        let shortcut = Shortcut { name, _, isIn in
            network = name
            while !(await isIn()) { try await Task.sleep(for: .milliseconds(50)) }
        }
        shortcut.own = { "127.0.0.1" }
        shortcut.door = { listener.port }
        shortcut.tell = { talk.tell($0, $1) }
        talk.onNote = { shortcut.heard($0, $1) }

        let line = Line(await links.first { _ in true }!, Secret("дом"), isCaller: false)
        var taking = Receiving(line: line, inbox: desk.appending(path: "short-inbox"), target: desk.appending(path: "short-apple"), onHello: { _, _ in "pass" })
        taking.freeSpace = { _ in 1 << 50 }
        _ = try await taking.run()
        #expect(network.hasPrefix("DIRECT-AX-"))
        #expect(talk.isIdle, "Bluetooth остался свободен")

        let place = try #require(shortcut.place)
        let mine = Line(NWConnection(to: place, using: Secret.road()), Secret("дом"), isCaller: true)
        try await Sending(line: mine, me: Hello(id: "mac", name: "Mac"), chosen: [desk.appending(path: "Дом")], id: UUID().uuidString).run()
        await mine.close()
    }
}
