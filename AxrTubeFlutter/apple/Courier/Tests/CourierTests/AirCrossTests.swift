import Foundation
import Network
import Testing
@testable import Courier

/// Дорога Bluetooth между движками Apple и Android (`AirCrossTest.kt`), вместо самого Bluetooth обычное соединение.
struct AirCrossTests {
    @MainActor
    private func road(_ desk: URL) async throws -> AirTalk {
        let file = desk.appending(path: "air.port")
        var text: String?
        for _ in 0..<600 where text == nil { text = try? String(contentsOf: file, encoding: .utf8); try await Task.sleep(for: .milliseconds(100)) }
        var input: InputStream?, output: OutputStream?
        Stream.getStreamsToHost(withName: "127.0.0.1", port: Int(try #require(text))!, inputStream: &input, outputStream: &output)
        return AirTalk(input!, output!, me: Peer(id: "mac", name: "Mac"), Secret("дом"))
    }

    @MainActor
    @Test(.enabled(if: CrossTests.desk != nil)) func вОбеСтороныПоОднойДороге() async throws {
        let desk = CrossTests.desk!, listener = try NWListener(using: Secret.road(), on: .any)
        let (links, link) = AsyncStream<NWConnection>.makeStream()
        listener.newConnectionHandler = { link.yield($0) }
        listener.start(queue: .global())
        while listener.port == nil || listener.port == 0 { try await Task.sleep(for: .milliseconds(20)) }

        // Первая дорога: звонит Android.
        var talk = try await road(desk), peer: Peer?
        talk.door = { listener.port }
        talk.onPeer = { peer = $0 }
        let line = Line(await links.first { _ in true }!, Secret("дом"), isCaller: false)
        var taking = Receiving(line: line, inbox: desk.appending(path: "air-inbox"), target: desk.appending(path: "air-apple"), onHello: { _, _ in "pass" })
        taking.freeSpace = { _ in 1 << 50 }
        _ = try await taking.run()
        #expect(peer?.name == "Pixel")

        // Вторая: звоним мы, как `Air`, через свою же дверь.
        talk = try await road(desk)
        while !talk.isIdle { try await Task.sleep(for: .milliseconds(20)) }
        let own = try NWListener(using: .tcp, on: .any)
        own.newConnectionHandler = { next in MainActor.assumeIsolated { #expect(talk.call(next)) } }
        own.start(queue: .main)
        while own.port == nil || own.port == 0 { try await Task.sleep(for: .milliseconds(20)) }
        let mine = Line(NWConnection(host: "127.0.0.1", port: own.port!, using: Secret.road()), Secret("дом"), isCaller: true)
        try await Sending(line: mine, me: Hello(id: "mac", name: "Mac"), chosen: [desk.appending(path: "Дом")], id: UUID().uuidString).run()
        await mine.close()
        try await Task.sleep(for: .seconds(2))
        #expect(!talk.isIdle)
    }
}
