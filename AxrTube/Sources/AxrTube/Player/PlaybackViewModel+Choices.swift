import AVFoundation
import AxrTubeCore

// MARK: - Выбор пользователя в плеере

extension PlaybackViewModel {
    /// Меняет настройку и здесь, и на диске.
    private func remember(_ change: (inout AppSettings) -> Void) {
        change(&settings)
        saveSettings?(change)
    }

    // MARK: Качество и скорость

    public func chooseQuality(_ format: VideoFormat?) {
        remember { $0.preferredQuality = format.flatMap { .from(height: $0.height) } ?? .auto }
        selectFormat(format)
    }

    public func chooseSpeed(_ speed: Double) {
        remember { $0.playbackSpeed = speed }
        setPlaybackSpeed(speed)
    }

    // MARK: Звук

    public var availableAudioTracks: [AudioTrack] { sound.tracks }
    public var selectedAudioTrack: AudioTrack? { sound.selected }

    /// `nil` — пусть выбирает приложение.
    public func selectAudioTrack(_ track: AudioTrack?) {
        remember { $0.preferredAudioLanguage = track?.languageCode }
        sound.select(track)
    }

    func loadAudioTracks(from item: AVPlayerItem) {
        sound.read(from: item, wanted: settings.preferredAudioLanguage)
    }

    // MARK: Субтитры

    public internal(set) var availableCaptions: [CaptionTrack] {
        get { captionsManager.availableCaptions }
        set { captionsManager.availableCaptions = newValue }
    }

    public var selectedCaption: CaptionTrack? { captionsManager.selectedCaption }

    /// `nil` выключает субтитры и в следующих роликах.
    public func selectCaption(_ track: CaptionTrack?) {
        remember { $0.preferredCaptionLanguage = track?.languageCode }
        captionsManager.selectCaption(track, currentTime: currentTime)
    }

    /// Дорожки стали известны: включить запомненный язык и приготовить стенограмму.
    func showCaptions(_ tracks: [CaptionTrack]) {
        guard let identity = captionsManager.activePlaybackIdentity else {
            availableCaptions = tracks
            return
        }
        _ = captionsManager.applyAvailableCaptions(
            tracks, for: identity, preferredLanguage: settings.preferredCaptionLanguage, currentTime: currentTime
        )
    }

    // MARK: Оценка и таймер сна

    public func rate(_ wanted: LikeStatus) {
        guard hasAuthToken else {
            toastMessage = "Войдите, чтобы оценить видео"
            return
        }
        rating.toggle(wanted) { [weak self] in self?.toastMessage = "Не удалось сохранить оценку" }
    }

    public func setSleepTimer(minutes: Int?) {
        sleepTimer.set(minutes) { [weak self] in self?.pausePlayback(reason: "sleep timer") }
    }

    // MARK: Вход

    public func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) {
        if let known = authSnapshotGeneration, snapshot.generation <= known { return }
        let wasSignedIn = hasAuthToken
        authSnapshotGeneration = snapshot.generation
        hasAuthToken = snapshot.accessToken != nil
        // Адреса отметок принадлежат аккаунту: после выхода по ним ходить нельзя.
        if wasSignedIn || !hasAuthToken { tracker.setTrackingURLs(nil) }

        let stillSignedIn = hasAuthToken
        authPropagationTask?.cancel()
        authPropagationTask = Task { [api] in
            let cache = VideoPreloadCache.shared
            await api.applyAuthSnapshot(snapshot)
            await cache.applyAuthSnapshot(snapshot)
            guard wasSignedIn, !Task.isCancelled else { return }
            if stillSignedIn { await cache.forgetTracking() } else { await cache.forgetAccount() }
        }
    }
}
