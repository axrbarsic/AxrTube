import AVFoundation
import AxrTubeCore

private let playerLog = AppLog(category: "Player")

// MARK: - Замена отказавшего источника

extension PlaybackViewModel {
    /// Что спросить у `SourceResolver` прямо сейчас.
    func sourceRequest(for video: Video) -> SourceResolver.Request {
        var request = SourceResolver.Request(video: video.id)
        request.isSignedIn = hasAuthToken
        request.remotePlayback = usesAirPlayRoute
        request.excluded = sourceAttempts.excluded(strict: usesAirPlayRoute)
        return request
    }

    /// Запоминает отказ играющего источника и ищет другой с того же места.
    /// `sourceFailed: false` — источник исправен, но не подходит для нового маршрута.
    func startSourceSearch(video: Video, error: Error?, sourceFailed: Bool = true) {
        if settings.policy.keepsSource { scheduleCombatRecovery(); return }
        if sourceFailed { noteSourceFailure() }
        sourceSearchTask?.cancel()
        let session = session
        let id = UUID()
        sourceSearchID = id
        sourceSearchTask = session.run { [weak self] in
            guard let self else { return }
            defer {
                if self.sourceSearchID == id {
                    self.sourceSearchID = nil
                    self.sourceSearchTask = nil
                }
            }
            try await self.searchSource(video: video, error: error, session: session)
        }
    }

    /// Отказ засчитывается источнику один раз, сколько бы сторожей его ни заметили.
    private func noteSourceFailure() {
        guard let source = playingSource else { return }
        playingSource = nil
        let watched = player.currentItem?.accessLog()?.events.reduce(0) { $0 + max(0, $1.durationWatched) } ?? 0
        sourceAttempts.failed(source.key, playedFor: watched)
        playerLog.notice("[source] отказал \(source.key), сыграно \(Int(watched)) с")
    }

    private func searchSource(video: Video, error original: Error?, session: PlaybackSession) async throws {
        let position = pendingSeekTarget ?? savedPositionToRestore
            ?? (usesAirPlayRoute ? airPlayHandoffPosition() : nil) ?? currentTime
        if position > 0 { savedPositionToRestore = position }
        engine.prepare()
        cancelPlaybackProgressWatch()
        await VideoPreloadCache.shared.forgetPlayer(video.id)
        do {
            while sourceAttempts.canSearch {
                sourceAttempts.beginSearch()
                let request = sourceRequest(for: video)
                let source = try await session.wait { try await self.sourceResolver.resolve(request) }
                let isFirstAnswer = playerInfo == nil
                adoptSource(source, session: session)
                if isFirstAnswer { showCaptions(source.info.captionTracks) }
                if try await installSource(source, video: video, session: session) { return }
                noteSourceFailure()
            }
            failSourceSearch(original ?? PlaybackTransportError.failedWhilePlaying)
        } catch {
            guard !(error is CancellationError) else { throw error }
            playerLog.error("[source] поиск не удался: \(String(describing: error))")
            if try await playSavedStreamIfAvailable(video, session: session) { return }
            failSourceSearch(error)
        }
    }

    /// Крутилка не должна пережить поиск: иначе она закрывает сообщение об ошибке.
    private func failSourceSearch(_ problem: Error) {
        engine.fail(problem)
        updateNowPlayingPlayback()
    }
}
