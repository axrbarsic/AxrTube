import Foundation

/// Какие новинки подписок стоит скачать заранее, пока интернет бесплатный.
/// Звук лёгкий, около 10 МБ за полчаса, поэтому пределы щедрые: они лишь не дают забить телефон.
public enum FreshVideoPick {
    public static let window: TimeInterval = 3 * 86_400
    static let perChannel = 10
    /// Столько новинок держим на телефоне одновременно.
    static let together = 150
    static let longest: TimeInterval = 4 * 3600

    /// - Parameters:
    ///   - handled: то, что уже качали или удалили: второй раз не навязываем.
    ///   - kept: сколько новинок уже лежит.
    public static func choose(from videos: [Video], handled: Set<String>, skippedChannels: Set<String>, kept: Int, now: Date = Date()) -> [Video] {
        var taken: Set<String> = [], channels: [String: Int] = [:], chosen: [Video] = []
        for video in videos where chosen.count + kept < together {
            // У эфиров и премьер длительности нет: качать там пока нечего.
            guard !video.isShort, !video.isLive, let length = video.duration, length > 0, length <= longest,
                  !handled.contains(video.id), (video.watchProgress ?? 0) < 0.5, isFresh(video, now: now) else { continue }
            let channel = video.channelId ?? video.channelTitle
            guard !skippedChannels.contains(channel), channels[channel, default: 0] < perChannel, taken.insert(video.id).inserted else { continue }
            channels[channel, default: 0] += 1
            chosen.append(video)
        }
        return chosen
    }

    /// Без даты ролик не берётся: иначе у нового канала скачалась бы вся его история.
    public static func isFresh(_ video: Video, now: Date = Date()) -> Bool {
        if let age = video.publishedTimeText.flatMap(YouTubePublicationRelativeParser.approximateAge) { return age <= window }
        return video.publishedAt.map { now.timeIntervalSince($0) <= window + 86_400 } ?? false
    }
}
