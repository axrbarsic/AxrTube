import Foundation

/// Ответ с роликами → страница ленты или полки Главной.
enum FeedReader {
    private static let ads: Set = [
        "adSlotRenderer", "adRenderer", "adBreakServiceRenderer", "displayAdRenderer",
        "carouselAdRenderer", "inFeedAdLayoutRenderer", "promotedVideoRenderer",
        "promotedSparklesVideoRenderer", "movingThumbnailRenderer",
    ]

    /// Всплывающие панели (описание канала, комментарии) листаются отдельно от ленты.
    private static let skipped = ads.union(["engagementPanelSectionListRenderer", "engagementPanels"])

    /// Все ролики подряд и код следующей страницы.
    static func page(_ response: JSON, title: String?) -> VideoGroup {
        var page = VideoGroup(title: title)
        response.walk { name, value in
            if skipped.contains(name) { return true }
            if let read = VideoReader.readers[name] {
                if let video = read(value) { page.videos.append(video) }
                return true
            }
            guard let next = nextPage(name, value) else { return false }
            page.nextPageToken = next
            return true
        }
        return page
    }

    /// Полки Главной с названиями. Если их нет, вся лента идёт одной группой.
    static func shelves(_ response: JSON) -> [VideoGroup] {
        var shelves: [VideoGroup] = [], next: String?
        response.walk { name, value in
            switch name {
            case "richShelfRenderer", "reelShelfRenderer":
                let videos = page(value, title: nil).videos
                if !videos.isEmpty { shelves.append(VideoGroup(title: value["title"].text, videos: videos, layout: .row)) }
                return true
            default:
                if let token = nextPage(name, value) { next = token }
                return skipped.contains(name)
            }
        }
        guard !shelves.isEmpty else {
            return [page(response, title: "Home")]
        }
        shelves[shelves.count - 1].nextPageToken = next
        return shelves
    }

    /// Код продолжения: на сайте и на телевизоре он записан по-разному.
    private static func nextPage(_ name: String, _ value: JSON) -> String? {
        switch name {
        case "continuationItemRenderer": value["continuationEndpoint"].first("continuationCommand")?["token"].string
        case "nextContinuationData": value["continuation"].string
        default: nil
        }
    }
}
