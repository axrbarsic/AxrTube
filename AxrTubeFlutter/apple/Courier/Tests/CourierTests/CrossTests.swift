import Foundation
import Network
import Testing
@testable import Courier

/// Разговор с движком Android (`CrossTest.kt`): обе проверки запускает `Tools/cross_parcels.sh`, без него они молчат.
/// В общей папке каждый оставляет свой порт и берёт посылку «дом».
struct CrossTests {
    static let desk = ProcessInfo.processInfo.environment["PARCEL_DESK"].map { URL(fileURLWithPath: $0) }

    @Test(.enabled(if: desk != nil)) func принимаемОтAndroid() async throws {
        let desk = Self.desk!, listener = try NWListener(using: Secret.road(), on: .any)
        let (links, link) = AsyncStream<NWConnection>.makeStream()
        listener.newConnectionHandler = { link.yield($0) }
        listener.stateUpdateHandler = { if case .ready = $0 { try? "\(listener.port!)".write(to: desk.appending(path: "apple.port"), atomically: true, encoding: .utf8) } }
        listener.start(queue: .global())
        defer { listener.cancel() }
        var turn = 0
        for await next in links {
            turn += 1
            let line = Line(next, Secret("дом"), isCaller: false), isFirst = turn == 1
            var taking = Receiving(line: line, inbox: desk.appending(path: "apple-inbox"), target: desk.appending(path: "apple-got"), onHello: { _, _ in "pass" })
            taking.freeSpace = { _ in 1 << 50 }
            if isFirst { taking.every = 0 }
            taking.onProgress = { _, bytes in if isFirst, bytes > 20_000_000 { await line.close() } }
            let got = try? await taking.run()
            #expect((got == nil) == isFirst)
            if !isFirst { break }
        }
    }

    @Test(.enabled(if: desk != nil)) func отправляемНаAndroid() async throws {
        let desk = Self.desk!, file = desk.appending(path: "android.port"), id = UUID().uuidString
        var text: String?
        for _ in 0..<600 where text == nil { text = try? String(contentsOf: file, encoding: .utf8); try await Task.sleep(for: .milliseconds(100)) }
        let port = NWEndpoint.Port(try #require(text))!
        var troubles = 0
        for turn in 1...2 {
            let line = Line(NWConnection(host: "127.0.0.1", port: port, using: Secret.road()), Secret("дом"), isCaller: true)
            do {
                try await Sending(line: line, me: Hello(id: "mac", name: "Mac"), chosen: [desk.appending(path: "Дом")], id: id).run()
            } catch { troubles += 1; print("попытка \(turn): \(error)") }
            await line.close()
        }
        #expect(troubles == 1, "первую попытку принимающий обрывает нарочно")
    }
}
