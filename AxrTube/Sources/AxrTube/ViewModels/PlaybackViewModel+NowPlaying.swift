import Foundation
#if canImport(UIKit)
import AxrTubeCore
#endif

// MARK: - Экран блокировки

extension PlaybackViewModel {
    /// Кнопки ставятся один раз; повторные вызовы ничего не меняют.
    func setupRemoteCommandCenter() {
        route.audio.startObserving()
        #if canImport(UIKit)
        remoteCommands.install { [weak self] in self?.perform($0) }
        #endif
    }

    func updateNowPlayingInfo() {
        #if canImport(UIKit)
        guard parkedVideoId == nil else { return }
        guard let video = playerInfo?.video ?? currentVideo else {
            nowPlaying.clear()
            return
        }
        nowPlaying.publish(NowPlayingSnapshot(
            videoID: video.id, title: video.title, channel: video.channelTitle,
            isAudio: video.localMediaKind == .audio, isLive: video.isLive,
            elapsed: currentTime, rate: nowPlayingRate, duration: duration,
            artworkURL: settings.policy.allows(.artwork) ? video.thumbnailURL : nil,
            hasNext: hasNext, hasPrevious: hasPrevious
        ))
        #endif
    }

    func updateNowPlayingPlayback() {
        #if canImport(UIKit)
        guard parkedVideoId == nil else { return }
        if !nowPlaying.refresh(elapsed: currentTime, rate: nowPlayingRate),
           currentVideo != nil, player.currentItem != nil {
            updateNowPlayingInfo()
        }
        #endif
    }

    func clearNowPlayingInfo() {
        #if canImport(UIKit)
        nowPlaying.clear()
        #endif
    }

    #if canImport(UIKit)
    private var nowPlayingRate: Double { isPlaying ? Double(player.rate) : 0 }

    private func perform(_ command: RemoteCommand) {
        route.record("remote.command", "\(command)")
        switch command {
        case .play: route.userPlay(reason: "Lock Screen Play")
        case .pause: route.remotePause(reason: "Lock Screen Pause")
        case .toggle where isPlaying: route.remotePause(reason: "Lock Screen Toggle Pause")
        case .toggle: route.userPlay(reason: "Lock Screen Toggle Play")
        case .skip(let seconds): seekRelative(seconds: seconds)
        case .seek(let position): seek(to: position)
        case .next: playNext()
        case .previous: playPrevious()
        }
    }
    #endif
}
