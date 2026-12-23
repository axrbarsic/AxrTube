import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Player")

extension Video {
    /// Место в очереди «Воспроизвести следующим»; `nil`, если ролик открыт не из неё.
    var queuePlace: Int? { playlistId == CurrentQueueStore.playlistID ? playlistIndex : nil }
}

// MARK: - Следующий и предыдущий ролик

extension PlaybackViewModel {
    private enum Cause { case button, end }

    public func playNext() { advance(.button) }

    public func playPrevious() {
        guard let previous = history.popLast() else { return }
        hasPrevious = !history.isEmpty
        selectVideo(previous, recordHistory: false)
    }

    public func handlePlaybackEnd() {
        if settings.loopEnabled || loopsCurrentItem {
            player.seek(to: .zero)
            requestPlaybackStart(reason: "loop")
            return
        }
        guard !videoEnded else { return }
        videoEnded = true
        pausePlayback(reason: "end of playback")
        advance(.end)
    }

    /// Сначала очередь, а когда она закончилась — рекомендации.
    private func advance(_ cause: Cause) {
        navigationTask?.cancel()
        guard let place = currentVideo?.queuePlace else {
            playRecommended(cause)
            return
        }
        let session = session
        let command = route.interruption.generation
        navigationTask = session.run { [self] in
            let next = try await session.wait {
                cause == .end && settings.queueShuffleEnabled
                    ? await currentQueue.remainingVideos(after: place).randomElement()
                    : await currentQueue.videoAt(index: place + 1)
            }
            guard isStillWanted(cause, command) else { return }
            if let next {
                load(video: next)
            } else {
                log.notice("[next] очередь закончилась")
                try await session.wait { await currentQueue.clear() }
                if isStillWanted(cause, command) { playRecommended(cause) }
            }
        }
    }

    /// Пока искали следующий ролик, могли нажать «Пауза» или «Повторить»: тогда сам он не включится.
    private func isStillWanted(_ cause: Cause, _ command: UInt) -> Bool {
        cause == .button || route.interruption.generation == command
    }

    private func playRecommended(_ cause: Cause) {
        guard cause == .button || settings.autoplayEnabled || settings.shuffleEnabled else { return }
        if let next = recommended(cause) {
            load(video: next)
        } else if settings.policy.defersExtras {
            // В боевом режиме рекомендации скачиваются, только когда понадобились.
            let session = session
            let command = route.interruption.generation
            navigationTask = session.run { [self] in
                try await session.wait { await loadCombatRecommendations() }
                if isStillWanted(cause, command), let next = recommended(cause) { load(video: next) }
            }
        }
    }

    /// YouTube часто советует ролик, с которого только что ушли: без проверки два ролика играли бы по кругу.
    private func recommended(_ cause: Cause) -> Video? {
        let watched = Set(history.map(\.id))
        let fresh = relatedVideos.filter { !watched.contains($0.id) }
        let choices = fresh.isEmpty ? relatedVideos : fresh
        return cause == .end && settings.shuffleEnabled ? choices.randomElement() : choices.first
    }

    /// Ролики очереди готовятся заранее и открываются без ожидания.
    func prefetchQueue(from place: Int) {
        guard settings.policy.allows(.preload) else { return }
        let categories = settings.activeSponsorCategories
        Task { [currentQueue] in
            for (index, priority) in [(place, PrefetchPriority.nextInQueue), (place + 1, .visible)] {
                guard let video = await currentQueue.videoAt(index: index) else { return }
                await VideoPreloadCache.shared.prefetch(video.id, categories: categories, priority: priority)
            }
        }
    }

    // MARK: - Главы

    public var currentChapter: Chapter? { chapters.last { $0.startTime <= currentTime } }

    public var hasVisibleEndCards: Bool { endCards.contains { $0.isVisible(at: currentTime) } }
}

extension EndCard {
    /// Плеер показывает только ссылки на ролики.
    func isVisible(at time: TimeInterval) -> Bool {
        style == .video && videoId != nil && (startMs...max(startMs, endMs)).contains(Int(time * 1000))
    }
}
