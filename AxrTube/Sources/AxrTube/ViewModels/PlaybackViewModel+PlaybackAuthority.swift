import AVFoundation
#if canImport(UIKit)
import UIKit
#endif
import AxrTubeCore

private let playerLog = AppLog(category: "PlaybackTransport")

enum PlaybackTransportError: LocalizedError, Equatable {
    case localPreparationTimedOut, localCannotOpen, localStalled
    case startupDidNotAdvance, failedWhilePlaying, streamStalled

    var errorDescription: String? {
        switch self {
        case .localPreparationTimedOut:
            return "Сохранённый файл слишком долго открывается."
        case .localCannotOpen:
            return "Сохранённый файл не открылся."
        case .localStalled:
            return "Сохранённый файл перестал играть."
        case .startupDidNotAdvance:
            return "Ролик не начался вовремя."
        case .failedWhilePlaying:
            return "Воспроизведение прервалось."
        case .streamStalled:
            return "Данные так и не пришли. Проверьте интернет."
        }
    }
}

extension PlaybackViewModel {
    /// All deliberate pauses must revoke deferred starts, not just stop AVPlayer.
    func pausePlayback(reason: String) {
        route.userPause(reason: reason)
    }

    /// Завершает сессию ролика: её задачи отменены, поздние ответы отброшены.
    func invalidatePlaybackWork() {
        cancelVerifiedAirPlaySeek()
        airPlayReturnCoordinator.reset()
        latestExplicitSeek = nil
        engine.beginSession()
        combatRecovery.cancel()
        detachItemLifecycle()
        localTransportRepairTask?.cancel()
        localTransportRepairTask = nil
        localTransportRepairUsed = false
        localTransportRepairTarget = nil
        playbackSeekDeadlineTask?.cancel()
        playbackSeekDeadlineTask = nil
        cancelStreamTransition()
        navigationTask?.cancel()
        navigationTask = nil
        pendingSeekTarget = nil
        seekSequence &+= 1
        savedPositionToRestore = nil
        cancelScrub()
        cancelStallRecovery()
    }

    func restoreWatchPositionIfNeeded() {
        guard let position = savedPositionToRestore else { return }
        savedPositionToRestore = nil
        seek(to: position, restoring: true)
    }

    /// An AVPlayerItem can remain unknown indefinitely on a broken stream.
    /// AsyncStream's iterator is cancellable, so the losing wait does not
    /// hold the task group open on either timeout or item replacement.
    static func waitForPlaybackItemStatus(_ item: AVPlayerItem,
                                          timeout: Duration = .seconds(10)) async -> AVPlayerItem.Status? {
        let statuses = item.statusStream
        return await withTaskGroup(of: AVPlayerItem.Status?.self) { group in
            group.addTask {
                for await status in statuses where status != .unknown { return status }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    /// The single rate-writing boundary for asynchronous media preparation.
    /// Returning false for a stale item must never pause the newer item.
    @discardableResult
    func requestPlaybackStart(expectedItem: AVPlayerItem? = nil, rate: Float? = nil,
                              reason: String = "media prepared",
                              sessionAlreadyActivated: Bool = false) -> Bool {
        guard !Task.isCancelled else { return false }
        if let expectedItem, player.currentItem !== expectedItem { return false }
        route.observeOutput()
        guard let item = player.currentItem, route.allowsPlayback,
              playbackSceneState != .background || settings.backgroundPlaybackEnabled else {
            engine.pause()
            return false
        }
        // Remote pause remains authoritative during its short classification
        // window, while we wait to distinguish it from a true interruption.
        guard !route.isClassifyingPause,
              sessionAlreadyActivated || route.activateSession(reason: reason),
              route.allowsPlayback else {
            engine.pause()
            return false
        }
        if usesAirPlayRoute {
            if handOffPrivateAsset(item) { return true }
            if deferStartUntilAirPlaySeek(item, rate: rate) { return false }
        }
        engine.start(rate: rate ?? Float(settings.playbackSpeed), immediately: !usesAirPlayRoute)
        watchPlaybackProgress(of: item, timeout: startupTimeout)
        return true
    }

    /// На слабой сети один сегмент боевого режима может идти дольше 15 секунд.
    var startupTimeout: Duration {
        if isFullyCached && currentItemIsProxied { return .seconds(5) }
        return settings.policy.startTimeout
    }

    func cancelPlaybackProgressWatch() {
        playbackProgressTask?.cancel()
        playbackProgressTask = nil
        playbackProgressItem = nil
        playbackProgressIntent = nil
    }

    /// Neither a start command nor .readyToPlay confirms advancing playback.
    /// Sample the media clock; both audio and video can advance, but even an
    /// advancing clock doesn't prove that a layer is displaying video frames.
    func watchPlaybackProgress(of item: AVPlayerItem, timeout: Duration = .seconds(15),
                               timeoutError: PlaybackTransportError = .startupDidNotAdvance) {
        guard player.currentItem === item else { return }
        let intent = route.generation
        if playbackProgressTask != nil, playbackProgressItem === item, playbackProgressIntent == intent { return }
        cancelPlaybackProgressWatch()
        playbackProgressItem = item
        playbackProgressIntent = intent
        let session = session
        let baseline = player.currentTime().seconds
        let initialSeekSequence = seekSequence
        playbackProgressTask = session.run { [weak self, weak item] in
            defer {
                // A cancelled watch cannot clear its replacement's state.
                if !Task.isCancelled {
                    self?.playbackProgressTask = nil
                    self?.playbackProgressItem = nil
                    self?.playbackProgressIntent = nil
                }
            }
            let clock = ContinuousClock()
            let interval = Duration.milliseconds(200)
            let started = clock.now
            var lastSample = started
            var activeWait = Duration.zero
            var reference = baseline
            var seek = initialSeekSequence
            while true {
                try await session.sleep(interval)
                guard let self, let item, self.player.currentItem === item, self.route.generation == intent,
                      self.parkedVideoId == nil, !self.videoEnded,
                      self.route.allowsPlayback else { return }
                if item.status == .failed {
                    if self.repairLocalTransport(item, seekTo: self.pendingSeekTarget) { return }
                    self.failCurrentPlaybackItem(item, problem: .failedWhilePlaying)
                    return
                }
                let now = clock.now
                let elapsed = lastSample.duration(to: now)
                lastSample = now
                let position = self.player.currentTime().seconds
                let isSeeking = self.pendingSeekTarget != nil || self.isScrubbing
                    || self.isQualityChangePending
                if self.seekSequence != seek || isSeeking || !reference.isFinite || position < reference {
                    seek = self.seekSequence
                    reference = position
                } else if position.isFinite, position - reference >= 0.05, self.player.timeControlStatus == .playing {
                    self.localTransportRepairUsed = false
                    if !self.isPlaying {
                        self.engine.noteAdvancing()
                        self.updateNowPlayingPlayback()
                    }
                    playerLog.debug("Media clock advanced; not a first-frame measurement (\(started.duration(to: now)))")
                    return
                }
                // Lock, app suspension and an interactive drag are not startup failures.
                guard self.playbackSceneState == .active, !self.isScrubbing else { continue }
                if self.usesAirPlayRoute && isSeeking && self.pendingSeekTarget != nil &&
                   self.playbackSeekDeadlineTask != nil { continue }
                activeWait += min(elapsed, .seconds(1))
                if activeWait >= (self.usesAirPlayRoute ? max(timeout, .seconds(25)) : timeout) {
                    if self.repairLocalTransport(item, seekTo: self.pendingSeekTarget) { return }
                    self.failCurrentPlaybackItem(item, problem: timeoutError)
                    return
                }
            }
        }
    }

    /// Terminal item errors must revoke pending play and late seek/loader work.
    /// Keep the selection so the user can retry, but detach only the failed item.
    func failCurrentPlaybackItem(_ item: AVPlayerItem, problem: PlaybackTransportError) {
        guard !Task.isCancelled, player.currentItem === item, parkedVideoId == nil else { return }
        if recoverCombatItem(item) { return }
        // Упавший элемент ещё стоит в плеере, пока идёт поиск другого источника:
        // сторож не должен отменять поиск и показывать ошибку.
        if sourceSearchTask != nil { return }
        if let video = currentVideo, video.localFileURL == nil, sourceAttempts.canSearch,
           playingSource != nil || item.status == .failed {
            startSourceSearch(video: video, error: item.error ?? problem)
            return
        }
        // Preserve only system error domain/code before dropping the failed item.
        // Descriptions and userInfo can contain signed media URLs.
        if let error = item.error as NSError? {
            let domain: String
            switch error.domain {
            case AVFoundationErrorDomain, NSURLErrorDomain, NSOSStatusErrorDomain, NSPOSIXErrorDomain, NSCocoaErrorDomain:
                domain = error.domain
            default:
                domain = "Other"
            }
            playerLog.error("Terminal player item error (\(domain): \(error.code))")
        }
        invalidatePlaybackWork()
        cancelPendingStreamRecovery()
        quality.cancel()
        itemObserverTask?.cancel()
        itemObserverTask = nil
        endStreamCacheSession()
        engine.pause()
        item.cancelPendingSeeks()
        engine.install(nil)
        moveWatchedOwner(to: nil)
        engine.fail(problem)
        updateNowPlayingPlayback()
    }

    /// Last-line protection for system/KVO and legacy rate writers. It does not
    /// infer silence from quiet media, nor invent a new playback intent.
    @discardableResult
    func enforcePlaybackAuthority() -> Bool {
        guard !route.allowsPlayback else { return false }
        engine.pause()
        return true
    }
}
