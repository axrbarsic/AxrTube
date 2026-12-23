import Foundation
import AxrTubeCore

// MARK: - Пуск, скорость и показ кнопок

extension PlaybackViewModel {
    public func togglePlayPause() {
        if videoEnded {
            seek(to: 0)
            videoEnded = false
            route.userPlay(reason: "Player Controls Replay")
        } else if isPlaying {
            route.userPause(reason: "Player Controls Pause")
        } else {
            route.userPlay(reason: "Player Controls Play")
        }
        showControls()
        updateNowPlayingPlayback()
    }

    // MARK: Скорость

    /// Любая скорость, кроме нуля, запускает AVPlayer, поэтому на паузе она только запоминается.
    public func setPlaybackSpeed(_ speed: Double) {
        if isPlaying { requestPlaybackStart(rate: Float(speed), reason: "playback speed") }
    }

    /// Долгое нажатие на видео: двойная скорость, пока палец на экране.
    public func beginHoldSpeed() {
        guard isPlaying, !isHoldingToSpeed else { return }
        isHoldingToSpeed = true
        setPlaybackSpeed(2)
    }

    public func endHoldSpeed() {
        guard isHoldingToSpeed else { return }
        isHoldingToSpeed = false
        setPlaybackSpeed(settings.playbackSpeed)
    }

    // MARK: Кнопки поверх видео

    public func showControls() {
        controlsVisible = true
        scheduleControlsHide()
    }

    public func hideControls() {
        controlsTimer?.cancel()
        controlsVisible = false
    }

    public func toggleControls() {
        if controlsVisible { hideControls() } else { showControls() }
    }

    /// На весь экран кнопки держатся в полтора раза дольше: до них дальше тянуться.
    var controlsTimeout: Duration {
        .seconds(Double(settings.controlsHideTimeout) * (isLandscape ? 1.5 : 1))
    }

    func scheduleControlsHide() {
        controlsTimer?.cancel()
        let timeout = controlsTimeout
        controlsTimer = Task { [weak self] in
            guard (try? await Task.sleep(for: timeout)) != nil, let self else { return }
            if isScrubbing { scheduleControlsHide() } else { controlsVisible = false }
        }
    }
}
