import Foundation

/// Filter the displayed catalogue, not its cursor: an empty filtered page may
/// have additional items further down the server feed.
public enum SubscriptionFeedFilter: String, CaseIterable, Identifiable, Sendable {
    case all, today, videos, shorts, live
    public var id: String { rawValue }

    public func apply(to videos: [Video], showShorts: Bool, now: Date = Date(), calendar: Calendar = .current) -> [Video] {
        FeedCatalogPolicy.visibleVideos(videos, showShorts: showShorts).filter { video in
            switch self {
            case .all: return true
            case .videos: return !video.isShort && !video.isLive
            case .shorts: return video.isShort
            case .live: return video.isLive
            case .today:
                let date = video.publishedAt ?? video.publishedTimeText
                    .flatMap(YouTubePublicationRelativeParser.approximateAge)
                    .map { now.addingTimeInterval(-$0) }
                guard let date, date <= now else { return false }
                return calendar.isDate(date, inSameDayAs: now)
            }
        }
    }
}
