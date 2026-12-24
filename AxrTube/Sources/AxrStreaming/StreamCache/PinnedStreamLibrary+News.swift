import Foundation

/// Новинки подписок, скачанные без просьбы: живут недолго и качаются только по бесплатной сети.
extension PinnedStreamLibrary {
    nonisolated static let freeNetworkMarker = "pin-free-network-only"
    private static let newsLifetime: TimeInterval = 7 * 86_400
    private static let heardLifetime: TimeInterval = 3600
    private static let newsLimit: Int64 = 4 << 30

    public var news: [PinnedStream] { entries.filter(\.isFromNews) }

    /// Сначала то, о чём попросили. Новинки в конце, а на платной сети их нет вовсе.
    public func pendingInOrder(onlyLight: Bool, hasFreeWiFi: Bool) -> [String] {
        let waiting = entries.filter { !$0.isComplete && (!onlyLight || $0.isLightAudio) }
        return (waiting.filter { !$0.isFromNews } + (hasFreeWiFi ? waiting.filter(\.isFromNews) : [])).map(\.videoId)
    }

    /// Новинку решили оставить: теперь это обычное сохранение, и само оно не удалится.
    /// Скачанный звук остаётся на диске, даже если просят ещё и видео.
    public func adopt(_ videoID: String, audioOnly: Bool, light: Bool) async {
        guard entry(videoID)?.isFromNews == true, let pin = await cache.pinGeneration(videoID) else { return }
        _ = await cache.storeNamed(Data("0".utf8), video: videoID, name: Self.freeNetworkMarker, expectedPin: pin)
        let keepsLight = light || audioOnly
        if !keepsLight {
            _ = await cache.storeNamed(Data("0".utf8), video: videoID, name: Self.audioOnlyMarker, expectedPin: pin)
        }
        guard let place = entries.firstIndex(where: { $0.videoId == videoID }) else { return }
        var updated = entries
        updated[place].fromNews = nil
        if !keepsLight {
            (updated[place].audioOnly, updated[place].lightAudio, updated[place].progress, updated[place].isComplete) = (false, nil, 0, false)
        }
        replace(updated)
    }

    /// Прослушанное, старое и всё сверх предела. Играющий ролик не трогаем.
    public func staleNews(playing: String?, now: Date = Date()) -> [String] {
        var bytes: Int64 = 0
        return news.sorted { $0.pinnedAt > $1.pinnedAt }.filter { entry in
            bytes += entry.bytes
            guard entry.videoId != playing else { return false }
            return bytes > Self.newsLimit || now.timeIntervalSince(entry.pinnedAt) > Self.newsLifetime
                || entry.watchedAt.map { now.timeIntervalSince($0) > Self.heardLifetime } == true
        }.map(\.videoId)
    }
}
