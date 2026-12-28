#if os(iOS) || os(macOS)
import MediaPlayer
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import AxrTubeCore

/// Что показать на экране блокировки.
struct NowPlayingSnapshot: Equatable {
    var videoID: String
    var title: String
    var channel: String
    var isAudio: Bool
    var isLive: Bool
    var elapsed: TimeInterval
    var rate: Double
    var duration: TimeInterval
    /// nil в боевом режиме: обложка стоит трафика.
    var artworkURL: URL?
    var hasNext: Bool
    var hasPrevious: Bool
}

// MediaPlayer зовёт это замыкание со своей очереди. Созданное внутри метода
// @MainActor, оно унаследовало бы изоляцию и роняло приложение.
private func artworkProvider(_ image: SystemImage) -> (CGSize) -> SystemImage { { _ in image } }

/// Экран блокировки и Dynamic Island: единственный, кто пишет в `MPNowPlayingInfoCenter`.
/// Данные хранятся здесь: чтение обратно из системы во время её работы роняет приложение.
@MainActor
final class NowPlayingController {
    private(set) var info: [String: Any] = [:]
    private(set) var artworkVideoID: String?
    var artwork: SystemImage?
    private var source = NowPlayingSourceState()
    private var artworkTask: Task<Void, Never>?

    func publish(_ snapshot: NowPlayingSnapshot) {
        let generation = source.activate(itemKey: snapshot.videoID)
        info = [
            MPMediaItemPropertyTitle: snapshot.title,
            MPMediaItemPropertyArtist: snapshot.channel,
            MPNowPlayingInfoPropertyMediaType: (snapshot.isAudio
                ? MPNowPlayingInfoMediaType.audio : .video).rawValue as NSNumber,
            MPNowPlayingInfoPropertyIsLiveStream: snapshot.isLive as NSNumber,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: snapshot.elapsed as NSNumber,
            MPNowPlayingInfoPropertyPlaybackRate: snapshot.rate as NSNumber,
        ]
        if snapshot.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = snapshot.duration as NSNumber }
        if let url = snapshot.artworkURL {
            if artworkVideoID != snapshot.videoID {
                artworkVideoID = snapshot.videoID
                artwork = nil
                loadArtwork(url, videoID: snapshot.videoID, generation: generation)
            }
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(
                boundsSize: CGSize(width: 600, height: 600),
                requestHandler: artworkProvider(artwork ?? SystemImage()))
        }
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = snapshot.hasNext
        center.previousTrackCommand.isEnabled = snapshot.hasPrevious
        push()
    }

    /// false: показывать нечего, нужен полный `publish`. Словарь без названия
    /// система рисует пустой карточкой «No Audio».
    func refresh(elapsed: TimeInterval, rate: Double) -> Bool {
        guard !info.isEmpty else { return false }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed as NSNumber
        info[MPNowPlayingInfoPropertyPlaybackRate] = rate as NSNumber
        push()
        return true
    }

    func clear() {
        guard source.clear(generation: source.generation) else { return }
        artworkTask?.cancel()
        artwork = nil
        artworkVideoID = nil
        info = [:]
        push()
    }

    private func loadArtwork(_ url: URL, videoID: String, generation: UInt64) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await TrafficSession.shared.data(from: url, .artwork),
                  let image = SystemImage(data: data), let self, !Task.isCancelled,
                  self.source.accepts(generation: generation, itemKey: videoID) else { return }
            self.artwork = image
            self.info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(
                boundsSize: image.size, requestHandler: artworkProvider(image))
            self.push()
        }
    }

    /// Только синхронно на главном потоке: MediaPlayer проверяет очередь.
    private func push() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info.isEmpty ? nil : info
    }
}
#endif
