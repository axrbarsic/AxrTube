import AVFoundation

extension PlaybackViewModel {
    /// A UI dismissal may merely park the same item for re-use. It does not
    /// constitute leaving that video; only selection or actual discard does.
    func moveWatchedOwner(to destination: String?) {
        guard watchedVideoID != destination else { return }
        let old = watchedVideoID
        watchedVideoID = destination
        SavedStreamService.shared.playbackMoved(from: old, to: destination)
    }

    func breakWatchedContinuity() {
        guard let id = watchedVideoID else { return }
        SavedStreamService.shared.playbackDiscontinuity(videoID: id)
    }

    /// Read from the installed item, not a periodic callback's possibly stale
    /// timestamp nor the UI's projected scrub position or metadata duration.
    func sampleWatchedPlayback() {
        guard let item = watchedPlayerItem, player.currentItem === item,
              watchedGeneration == session.number, let id = currentVideo?.id,
              watchedVideoID == id, item.status == .readyToPlay else { return }
        let isPlaying = player.timeControlStatus == .playing && !isScrubbing
            && pendingSeekTarget == nil && !isLoading && !isQualityChangePending && parkedVideoId == nil
        SavedStreamService.shared.playbackProgress(
            videoID: id, time: item.currentTime().seconds, duration: item.duration.seconds,
            rate: Double(player.rate), transport: session.number, isPlaying: isPlaying
        )
    }
}
