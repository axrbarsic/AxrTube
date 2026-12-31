#if os(iOS)
import Foundation

/// Готовая фраза для телевизора: `sound` — сжатая речь.
public struct Piece: Sendable {
    public let index: Int
    public let at, end: Double
    public let text: String
    public let sound: Data
}

/// Ролик играет на телевизоре, а здесь только известно, где он сейчас. Между рассказами время идёт само.
@MainActor
final class AwayPlayer: DubbedPlayer {
    private static let slack = 2.0

    let id: String?
    private let phone: any DubbedPlayer
    private var told = (place: 0.0, at: 0.0)
    private var shown = 0.0
    private(set) var isSounding = false
    let pace: Float = 1
    var softness: Float = 1
    var isAway: Bool { phone.isAway }

    init(id: String, _ phone: any DubbedPlayer) { (self.id, self.phone) = (id, phone) }

    /// Рассказ идёт к нам по-разному долго. Чуть отставший — ещё не перемотка: часы просто ждут его.
    var place: Double {
        let real = told.place + (isSounding ? ProcessInfo.processInfo.systemUptime - told.at : 0)
        if real > shown || shown - real > Self.slack { shown = real }
        return shown
    }

    func tell(_ place: Double, isPlaying: Bool) {
        told = (place, ProcessInfo.processInfo.systemUptime)
        isSounding = isPlaying
    }
}
#endif
