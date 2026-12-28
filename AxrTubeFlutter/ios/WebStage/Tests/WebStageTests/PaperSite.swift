import Foundation
import Network

/// Сайт на этом же компьютере: один ответ на каждый путь.
final class PaperSite: @unchecked Sendable {
    struct Answer {
        var code = 200, type = "text/html; charset=utf-8", more: [String: String] = [:], body = Data()

        static func page(_ text: String, more: [String: String] = [:]) -> Answer { Answer(more: more, body: Data(text.utf8)) }
    }

    private let listener = try! NWListener(using: .tcp, on: .any)
    private let queue = DispatchQueue(label: "site")
    private let answer: @Sendable (_ path: String, _ head: String) -> Answer

    init(_ answer: @escaping @Sendable (String, String) -> Answer) { self.answer = answer }

    func open() async -> String {
        listener.newConnectionHandler = { [self] line in
            line.start(queue: queue)
            line.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, _, _ in
                let head = String(decoding: data ?? Data(), as: UTF8.self)
                let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                let back = answer(path, head)
                var lines = ["HTTP/1.1 \(back.code) OK", "Content-Type: \(back.type)", "Content-Length: \(back.body.count)", "Connection: close"]
                lines += back.more.map { "\($0): \($1)" }
                line.send(content: Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + back.body, completion: .contentProcessed { _ in line.cancel() })
            }
        }
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            listener.start(queue: queue)
        }
        return "http://127.0.0.1:\(listener.port!.rawValue)"
    }

    func close() { listener.cancel() }
}
