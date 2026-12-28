#if os(iOS) || os(macOS)
import Foundation

/// Другой плеер, который занял место обычного: на Mac фильмы из файлов играет не AVPlayer.
@MainActor
public protocol EmbeddedStandIn: AnyObject {
    func setPlaying(_ isOn: Bool)
    func toggle()
    func seek(to place: TimeInterval)
    var time: TimeInterval { get }
}

extension EmbeddedPlayer {
    func obey(_ command: RemoteCommand, _ other: any EmbeddedStandIn) {
        switch command {
        case .play: other.setPlaying(true)
        case .pause: other.setPlaying(false)
        case .toggle: other.toggle()
        case .next: onTurn?(true)
        case .previous: onTurn?(false)
        case .skip(let step): other.seek(to: other.time + step)
        case .seek(let place): other.seek(to: place)
        }
    }

    /// Что идёт сейчас, для «Пункта управления». Обложки у файла нет.
    public func announce(id: String, title: String, elapsed: TimeInterval, rate: Double, duration: TimeInterval) {
        nowPlaying.publish(NowPlayingSnapshot(
            videoID: id, title: title, channel: "", isAudio: false, isLive: false, elapsed: elapsed, rate: rate,
            duration: duration, artworkURL: nil, hasNext: true, hasPrevious: true
        ))
    }
}
#endif
