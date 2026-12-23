import Foundation
import AxrTubeCore

private let log = AppLog(category: "Player")

/// Запрос адресов отметок просмотра вместе с аккаунтом, для которого он сделан.
struct TrackingRequest {
    var saved: PlaybackTrackingURLs?
    var answer: Task<PlaybackTrackingURLs?, Never>?
    var account: UInt64?
}

// MARK: - Что не нужно для запуска: «Далее», заставки, вставки, отметки

extension PlaybackViewModel {
    /// Уходит одновременно с поиском источника, чтобы история просмотра не опаздывала.
    func trackingRequest(for video: Video, prepared: PreparedVideo) -> TrackingRequest {
        var request = TrackingRequest(saved: prepared.tracking, account: authSnapshotGeneration)
        if prepared.tracking == nil {
            request.answer = Task { [api] in await api.fetchAuthenticatedTrackingURLs(videoId: video.id) }
        }
        return request
    }

    /// Части независимы: медленный ответ одного сервиса не задерживает остальные.
    func loadExtras(for video: Video, info: PlayerInfo, prepared: PreparedVideo,
                    tracking: TrackingRequest, session: PlaybackSession) {
        session.run(priority: .utility) { [weak self] in try await self?.loadNext(video, saved: prepared.next, session: session) }
        session.run(priority: .utility) { [weak self] in
            try await self?.loadEndCards(video, info: info, saved: prepared.endCards, session: session)
        }
        session.run(priority: .utility) { [weak self] in try await self?.loadSponsorSegments(video, session: session) }
        session.run(priority: .utility) { [weak self] in
            try await self?.loadTracking(tracking, video: video, info: info, session: session)
        }
    }

    /// Свежее берётся из запаса, устаревшее — тоже, но обновляется к следующему разу.
    private func value<Value: Sendable>(_ saved: PreparedVideo.Saved<Value>?, session: PlaybackSession,
                                        fetch: @escaping @Sendable () async -> Value?) async throws -> Value? {
        guard let saved else { return try await session.wait { await fetch() } }
        if saved.isStale { Task(priority: .background) { _ = await fetch() } }
        return saved.value
    }

    private func loadNext(_ video: Video, saved: PreparedVideo.Saved<NextInfo>?, session: PlaybackSession) async throws {
        let next = try await value(saved, session: session) { [api] in
            guard let next = try? await api.fetchNextInfo(videoId: video.id) else { return nil }
            await VideoPreloadCache.shared.save(next, for: video.id)
            return next
        }
        if let status = next?.likeStatus { rating.show(status, for: video.id) }
        chapters = next?.chapters ?? []

        var related = next?.relatedVideos ?? []
        if related.isEmpty, !video.title.isEmpty {
            let similar = try await session.wait { try? await self.api.search(video.title) }
            related = Array(similar?.videos.prefix(20) ?? [])
        }
        relatedVideos = related.filter { $0.id != video.id }
        var queued: Video?
        if let place = video.queuePlace {
            queued = try await session.wait { await self.currentQueue.videoAt(index: place + 1) }
        }
        hasNext = !relatedVideos.isEmpty || queued != nil
        // Кнопка «Следующий» на экране блокировки узнаёт об этом только отсюда.
        updateNowPlayingInfo()

        let categories = settings.activeSponsorCategories
        for neighbour in relatedVideos.prefix(3) {
            await VideoPreloadCache.shared.prefetch(neighbour.id, categories: categories, priority: .neighbour)
        }
    }

    private func loadEndCards(_ video: Video, info: PlayerInfo, saved: PreparedVideo.Saved<[EndCard]>?,
                              session: PlaybackSession) async throws {
        if saved == nil, !info.endCards.isEmpty {
            endCards = info.endCards
            await VideoPreloadCache.shared.save(info.endCards, for: video.id)
            return
        }
        endCards = try await value(saved, session: session) { [api] in
            guard let cards = try? await api.fetchEndCards(videoId: video.id) else { return nil }
            await VideoPreloadCache.shared.save(cards, for: video.id)
            return cards
        } ?? []
    }

    /// Рекламные вставки внутри ролика. Одинаково в обычном и боевом режиме.
    func loadSponsorSegments(_ video: Video, session: PlaybackSession) async throws {
        guard settings.sponsorBlockEnabled, sponsors.segments.isEmpty,
              video.channelId.map({ settings.sponsorBlockExcludedChannels.keys.contains($0) }) != true else { return }
        let categories = settings.activeSponsorCategories
        let saved = try await session.wait { await VideoPreloadCache.shared.prepared(video.id).segments }
        let segments = try await value(saved, session: session) { [sponsorBlock] in
            guard let found = await sponsorBlock.fetchSegments(videoId: video.id, categories: categories) else { return nil }
            await VideoPreloadCache.shared.save(found, for: video.id)
            return found
        } ?? []
        sponsors.segments = segments.filter { $0.end - $0.start >= settings.sponsorBlockMinSegmentDuration }
        updateSkippedParts()
        log.notice("[sponsor] вставок \(sponsors.segments.count) из \(segments.count)")
    }

    private func loadTracking(_ request: TrackingRequest, video: Video, info: PlayerInfo,
                              session: PlaybackSession) async throws {
        var addresses = request.saved
        if addresses == nil {
            let fresh = try await session.wait { await request.answer?.value ?? info.trackingURLs }
            let accepted = try await session.wait {
                await VideoPreloadCache.shared.save(tracking: fresh, for: video.id, generation: request.account)
            }
            addresses = accepted ? fresh : nil
        }
        // Пока ждали ответ, могли выйти из аккаунта: чужую историю не трогаем.
        tracker.setTrackingURLs(request.account == authSnapshotGeneration ? addresses : nil)
    }
}
