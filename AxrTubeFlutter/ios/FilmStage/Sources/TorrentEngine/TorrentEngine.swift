import AxrTorrents
import Foundation

/// Движок торрентов rqbit. Слушает только этот телефон и только с паролем.
public enum TorrentEngine {
    public struct Problem: Error {
        public let text: String
    }

    /// Запуски идут по одному: второй ждёт первого.
    private static let line = DispatchQueue(label: "axrtube.torrents", qos: .userInitiated)

    /// Поднимает движок, а работающий перезапускает: после сна iPhone все его соединения мертвы.
    /// В сеть ходит только через интерфейс `net`; `any` — любой дорогой, `none` — никакой.
    public static func start(films: String, state: String, port: UInt16, pass: String, upload: UInt32, net: String) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            line.async {
                guard axr_torrents_start(films, state, port, pass, upload, net) != 0 else { return done.resume() }
                let words = axr_torrents_problem()
                defer { axr_torrents_free(words) }
                done.resume(throwing: Problem(text: words.map { String(cString: $0) } ?? ""))
            }
        }
    }

    /// Фильм читают, и всё, что плеер просит, уже на телефоне.
    public static var isEnough: Bool { axr_torrents_enough() != 0 }

    public static func stop() async {
        await withCheckedContinuation { done in
            line.async {
                axr_torrents_stop()
                done.resume()
            }
        }
    }
}
