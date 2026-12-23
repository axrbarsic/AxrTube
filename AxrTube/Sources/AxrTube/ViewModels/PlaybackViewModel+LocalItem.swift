import AVFoundation
#if canImport(UIKit)
import UIKit
#endif
import AxrTubeCore

private let playerLog = AppLog(category: "Player")

// MARK: - Local playback (downloaded files and saved streams)

extension PlaybackViewModel {
    /// Играет сохранённый ролик или его кэш: перед удалением плеер надо остановить.
    var playsFromLibrary: Bool {
        currentItemIsProxied || (player.currentItem?.asset as? AVURLAsset)?.url.isFileURL == true
    }

    /// Plays an item that needs no YouTube metadata request: a downloaded file
    /// or a saved stream served by the local cache proxy.
    func playLocalItem(_ item: AVPlayerItem, video: Video, label: String,
                       readinessTimeout: Duration = .seconds(10), resetRecommendations: Bool = true) {
        item.audioTimePitchAlgorithm = .spectral
        let session = session
        itemObserverTask?.cancel()
        engine.pause()
        engine.prepare()
        engine.install(item)
        observeItemLifecycle(item)
        setupRemoteCommandCenter()
        itemObserverTask = session.run { [weak self] in
            let status = try await session.wait { await Self.waitForPlaybackItemStatus(item, timeout: readinessTimeout) }
            guard let self, self.player.currentItem === item else { return }
            guard status == .readyToPlay else {
                if status == .failed, self.recoverInstalledFileAtStartup(item) {
                    return
                }
                let problem: PlaybackTransportError = status == nil ? .localPreparationTimedOut : .localCannotOpen
                self.failCurrentPlaybackItem(item, problem: problem)
                return
            }
            playerLog.notice("[benchmark] readyToPlay — local asset")
            self.restoreWatchPositionIfNeeded()
            self.loadAudioTracks(from: item)
            self.engine.finishPreparing()
            self.applyAudioOnlyDecision()
            // Don't queue a start before readiness. An explicit pause made while
            // preparing is also checked here before creating a new play request.
            self.requestPlaybackStart(expectedItem: item, reason: "local asset ready")
            self.updateNowPlayingPlayback()
        }
        // Рекомендации прежнего ролика не должны включиться после файла.
        if resetRecommendations {
            relatedVideos = []
            hasNext = false
        }
        updateNowPlayingInfo()
        playerLog.notice("[loadAsync] local playback: \(label)")
    }

    /// Reopen only the very same readable file selected for offline playback.
    /// Do not route an early failure for a cache proxy or online asset here.
    @discardableResult
    func recoverInstalledFileAtStartup(_ item: AVPlayerItem) -> Bool {
        guard player.currentItem === item,
              route.allowsPlayback, !currentItemIsProxied,
              let assetURL = (item.asset as? AVURLAsset)?.url, assetURL.isFileURL,
              let installedURL = currentVideo?.localFileURL, installedURL.isFileURL,
              assetURL.standardizedFileURL == installedURL.standardizedFileURL,
              FileManager.default.isReadableFile(atPath: installedURL.path) else { return false }
        return repairLocalTransport(item, seekTo: pendingSeekTarget)
    }

    /// One graph rebuild per stalled playback attempt. This reopens only the
    /// installed file or the same fully cached loopback session. It does not
    /// select a different source or cause a deliberately paused item to play.
    @discardableResult
    func repairLocalTransport(_ item: AVPlayerItem, seekTo requestedPosition: TimeInterval?) -> Bool {
        guard player.currentItem === item,
              playbackSceneState == .active, !isQualityChangePending, !videoEnded,
              parkedVideoId == nil, let video = currentVideo, let url = (item.asset as? AVURLAsset)?.url else { return false }
        let downloadedFile = url.isFileURL && video.localFileURL?.isFileURL == true
        let localCache = currentItemIsProxied && isFullyCached
        guard downloadedFile || localCache else { return false }
        if localTransportRepairTask != nil {
            if let requestedPosition, requestedPosition.isFinite {
                localTransportRepairTarget = (requestedPosition, seekSequence)
            }
            return true
        }
        guard !localTransportRepairUsed else { return false }
        localTransportRepairUsed = true
        let session = session
        localTransportRepairTarget = requestedPosition.map { ($0, seekSequence) }
        localTransportRepairTask = session.run { [weak self, weak item] in
            var replacedItem = false
            defer {
                if !Task.isCancelled {
                    self?.localTransportRepairTask = nil
                    self?.localTransportRepairTarget = nil
                    if !replacedItem { self?.localTransportRepairUsed = false }
                }
            }
            let repairedURL: URL? = downloadedFile ? url : try await session.wait {
                await HLSCachingProxy.shared.checkedLocalPlaybackURL(for: url)
            }
            guard let self, let item, self.player.currentItem === item,
                  !self.isQualityChangePending, self.playbackSceneState == .active else { return }
            guard let repairedURL else {
                self.failCurrentPlaybackItem(item, problem: .streamStalled)
                return
            }
            // A newer seek wins even if it already finished while the listener
            // was being checked; never replay an older requested position.
            let target = self.localTransportRepairTarget
            let preservedPosition = self.pendingSeekTarget
                ?? (target?.sequence == self.seekSequence ? target?.position : nil) ?? self.currentTime
            self.playbackSeekDeadlineTask?.cancel()
            self.playbackSeekDeadlineTask = nil
            self.seekSequence &+= 1
            self.pendingSeekTarget = nil
            item.cancelPendingSeeks()
            self.savedPositionToRestore = preservedPosition.isFinite ? max(0, preservedPosition) : nil
            let replacement = AVPlayerItem(url: repairedURL)
            replacement.preferredForwardBufferDuration = item.preferredForwardBufferDuration
            replacement.preferredMaximumResolution = item.preferredMaximumResolution
            replacement.preferredPeakBitRate = item.preferredPeakBitRate
            replacement.audioMix = item.audioMix
            replacement.videoComposition = item.videoComposition
            replacedItem = true
            self.playLocalItem(replacement, video: video, label: "local transport recovery", resetRecommendations: false)
        }
        return true
    }
}
