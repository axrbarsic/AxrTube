import AVFoundation
import AxrTubeCore

// MARK: - «Боевой режим»: рекламные вставки не скачиваются

extension PlaybackViewModel {
    /// Вставки, которые велено пропускать без вопроса. Кнопка «Пропустить» не в счёт: её могут и не нажать.
    private func skippable(_ segments: [SponsorSegment], in video: Video) -> SkippedParts {
        guard settings.policy.isCombat, settings.sponsorBlockEnabled, !video.isLive, library.entry(video.id) == nil,
              video.channelId.map({ settings.sponsorBlockExcludedChannels.keys.contains($0) }) != true else { return .none }
        return SkippedParts(segments.filter {
            settings.sponsorAction(for: $0.category) == .skip && $0.end > $0.start
                && $0.end - $0.start >= settings.sponsorBlockMinSegmentDuration
        }.map { $0.start...$0.end })
    }

    /// Вызывать, когда узнали вставки или изменились настройки.
    func updateSkippedParts() {
        guard let video = currentVideo else { return }
        let parts = skippable(sponsors.segments, in: video)
        guard parts != skippedParts else { return }
        skippedParts = parts
        limitCombatBuffer()
        Task { await HLSCachingProxy.shared.skip(parts, video: video.id) }
    }

    /// Вставки, известные с прошлого раза.
    func savedSkippedParts(_ video: Video) async -> SkippedParts? {
        guard let saved = await VideoPreloadCache.shared.prepared(video.id).segments else { return nil }
        let parts = skippable(saved.value, in: video)
        return parts.isEmpty ? nil : parts
    }

    /// Плеер просит звук на полминуты вперёд. Перед вставкой просит меньше, чтобы не скачать её саму.
    func limitCombatBuffer() {
        guard settings.policy.isCombat, currentItemIsProxied, let item = player.currentItem else { return }
        let wanted = skippedParts.forwardBuffer(at: currentTime, normal: Self.combatForwardBuffer)
        if item.preferredForwardBufferDuration != wanted { item.preferredForwardBufferDuration = wanted }
    }
}
