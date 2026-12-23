import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Player")

private enum PlaybackItemEvent: Sendable {
    case ended
    case timeJumped
    case stalled
    case failed(domain: String, code: Int)
}

/// Opaque tokens are only used by NotificationCenter's thread-safe removal API.
private struct PlaybackItemNotificationTokens: @unchecked Sendable {
    let values: [NSObjectProtocol]
}

private func playbackItemEvents(_ item: AVPlayerItem) -> AsyncStream<PlaybackItemEvent> {
    // Register synchronously, before the caller can issue a playback command.
    AsyncStream { continuation in
        let center = NotificationCenter.default
        let tokens = PlaybackItemNotificationTokens(values: [
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil) { _ in
                continuation.yield(.ended)
            },
            center.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: item, queue: nil) { _ in
                continuation.yield(.timeJumped)
            },
            center.addObserver(forName: AVPlayerItem.playbackStalledNotification, object: item, queue: nil) { _ in
                continuation.yield(.stalled)
            },
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: nil) { note in
                let underlying = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                continuation.yield(.failed(domain: underlying?.domain ?? "AVPlayerItem", code: underlying?.code ?? 0))
            }
        ])
        continuation.onTermination = { _ in
            for token in tokens.values { center.removeObserver(token) }
        }
    }
}

// MARK: - События элемента

extension PlaybackViewModel {
    func detachItemLifecycle() {
        itemLifecycleTask?.cancel()
        itemLifecycleTask = nil
        route.recentStall = nil
        breakWatchedContinuity()
        watchedPlayerItem = nil
        watchedGeneration = nil
        cancelPlaybackProgressWatch()
    }

    /// Transport subscriptions follow the installed AVPlayerItem, regardless of
    /// whether it came from a local file, quality switch or a fallback.
    func observeItemLifecycle(_ item: AVPlayerItem) {
        detachItemLifecycle()
        let session = session
        if player.currentItem === item {
            moveWatchedOwner(to: currentVideo?.id)
            watchedPlayerItem = item
            watchedGeneration = session.number
        }
        let events = playbackItemEvents(item)
        itemLifecycleTask = session.run { [weak self, weak item] in
            for await event in events {
                try session.check()
                guard let self, let item, self.player.currentItem === item else { return }
                switch event {
                case .ended:
                    self.handlePlaybackEnd()
                case .timeJumped:
                    self.breakWatchedContinuity()
                case .stalled:
                    guard self.route.allowsPlayback else { continue }
                    if self.route.hasAirPlayAudio && self.player.timeControlStatus == .playing { continue }
                    self.noteAirPlayTimelineTransition()
                    self.route.noteStall(for: item)
                    log.notice("[stall] \(self.currentTime) с")
                    self.beginStallRecovery(item: item, source: "item stalled")
                case .failed(let domain, let code):
                    log.error("AVPlayerItem failed before end (\(domain): \(code))")
                    if self.repairLocalTransport(item, seekTo: self.pendingSeekTarget) { continue }
                    self.failCurrentPlaybackItem(item, problem: .failedWhilePlaying)
                    return
                }
            }
        }
    }
}
