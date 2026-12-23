import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Хранилища на устройстве")
struct DeviceStoreTests {
    private let name = "device-\(UUID().uuidString)"

    // Очередь
    @Test func queueNumbersItsVideosAndKeepsThemUnique() async {
        let queue = CurrentQueueStore(suiteName: name)
        for id in ["a", "b", "a"] { await queue.append(.named(id)) }
        await queue.insertNext(.named("c"), afterIndex: 0)
        await queue.insertNext(.named("b"), afterIndex: 0)
        await queue.insertNext(.named("d"), afterIndex: -1)
        #expect(await queue.videos.map(\.id) == ["d", "a", "c", "b"])
        let third = await queue.videoAt(index: 2)
        #expect(third?.playlistId == CurrentQueueStore.playlistID && third?.playlistIndex == 2)
        #expect(await queue.remainingVideos(after: 1).map(\.playlistIndex) == [2, 3])
        #expect(await queue.asPlaylistInfo.videoCount == 4)
        #expect(await CurrentQueueStore(suiteName: name).videos.count == 4)
    }

    @Test func queueIgnoresPlacesThatNoLongerExist() async {
        let queue = CurrentQueueStore(suiteName: name)
        #expect(await queue.videoAt(index: 0) == nil)
        await queue.replaceAll(with: [.named("a"), .named("b"), .named("c")])
        await queue.remove(at: 9)
        await queue.move(from: [7], to: 0)
        await queue.move(from: [0], to: 99)
        #expect(await queue.videos.map(\.id) == ["a", "b", "c"])
        await queue.move(from: [0], to: 3)
        await queue.remove(at: 0)
        #expect(await queue.videos.map(\.id) == ["c", "a"])
        #expect(await queue.remainingVideos(after: .max).isEmpty)
        #expect(await queue.remainingVideos(after: .min).isEmpty)
        #expect(await queue.remainingVideos(after: -1).count == 2)
        await queue.clear()
        #expect(await CurrentQueueStore(suiteName: name).videos.isEmpty)
    }

    @Test func queueHoldsFiveHundredVideos() async {
        let queue = CurrentQueueStore(suiteName: name)
        await queue.replaceAll(with: (0..<600).map { .named("\($0)") })
        #expect(await queue.ensureAppended(.named("ещё")) == false)
        #expect(await queue.videos.count == 500)
    }

    // История поиска
    @Test func repeatedQueryMovesToTheTop() async {
        let history = SearchHistoryStore(suiteName: name)
        for query in ["кот", "дом", "  ", "КОТ"] { await history.add(query) }
        #expect(await history.all.map(\.query) == ["КОТ", "дом"])
        await history.remove("кот")
        await history.remove("нет такого")
        #expect(await SearchHistoryStore(suiteName: name).all.map(\.query) == ["дом"])
        for number in 0..<60 { await history.add("\(number)") }
        #expect(await history.all.count == 50)
        #expect(await history.all.first?.query == "59")
        await history.clear()
        #expect(await history.all.isEmpty)
    }

    // Подписки гостя
    @Test func guestSubscriptions() async {
        let store = LocalSubscriptionStore(suiteName: name)
        await store.follow(LocalChannel(id: "1", title: "Яблоко"))
        await store.follow(LocalChannel(id: "2", title: "альфа"))
        await store.follow(LocalChannel(id: "1", title: "Другое"))
        #expect(await store.allChannels().map(\.id) == ["2", "1"])
        #expect(await store.allChannelsSortedBySubscriptionDate().map(\.id) == ["2", "1"])
        await store.updateMetadata(channelId: "2", title: "Бета", thumbnailURL: nil)
        await store.updateMetadata(channelId: "3", title: "Чужой", thumbnailURL: nil)
        await store.unfollow(channelId: "1")
        #expect(await LocalSubscriptionStore(suiteName: name).allChannels().map(\.title) == ["Бета"])
        #expect(await !store.isFollowing("1"))
        #expect(LocalChannel(id: "1", title: "К").toChannel().isSubscribed)
    }

    // RSS
    @Test func rssFeedsAreUniqueByAddress() async {
        let store = RSSFeedStore(suiteName: name), address = URL(string: "https://a/b")!
        let feed = RSSFeedInfo(title: "Лента", feedURL: address)
        #expect(await store.add(feed))
        #expect(await !store.add(RSSFeedInfo(title: "Она же", feedURL: address)))
        await store.setActive(feed.id, to: false)
        await store.setActive(UUID(), to: true)
        #expect(await RSSFeedStore(suiteName: name).feeds.map(\.isActive) == [false])
        await store.remove(feed.id)
        #expect(await RSSFeedStore(suiteName: name).feeds.isEmpty)
    }
}

@Suite("Простые правила")
struct SmallRulesTests {
    @Test(arguments: [(-10.0, "0:00"), (0, "0:00"), (65, "1:05"), (3599, "59:59"), (3600, "1:00:00"), (86399, "23:59:59")])
    func duration(seconds: Double, text: String) { #expect(formatDuration(seconds) == text) }

    @Test func shortsAndSubscriptionFilters() {
        let now = Date(), day = 86_400.0
        var live = Video.named("live", at: now.timeIntervalSince1970)
        live.isLive = true
        let videos: [Video] = [.named("v", at: now.timeIntervalSince1970), .named("s", at: now.timeIntervalSince1970), live,
                               .named("old", at: now.timeIntervalSince1970 - 3 * day)]
        func ids(_ filter: SubscriptionFeedFilter, shorts: Bool = true) -> [String] {
            filter.apply(to: videos, showShorts: shorts).map(\.id)
        }
        #expect(ids(.all) == ["v", "s", "live", "old"] && ids(.all, shorts: false) == ["v", "live", "old"])
        #expect(ids(.shorts) == ["s"] && ids(.shorts, shorts: false).isEmpty)
        #expect(ids(.videos) == ["v", "old"] && ids(.live) == ["live"])
        #expect(ids(.today).contains("v") && !ids(.today).contains("old"))
        #expect(FeedCatalogPolicy.visibleVideos(videos, showShorts: false).count == 3)
    }

    /// Shorts узнаётся по ссылке, а не по длительности.
    @Test(arguments: [("reelWatchEndpoint", true), ("watchEndpoint", false)])
    func shortIsKnownByItsLink(link: String, isShort: Bool) {
        let card: [String: Any] = ["rendererContext": ["commandContext": ["onTap": ["innertubeCommand": [link: ["videoId": "abc"]]]]]]
        let row: [String: Any] = ["videoId": "xyz", "title": ["simpleText": "Т"], "dateText": ["simpleText": "6 дней назад"],
                                  "navigationEndpoint": [link: ["videoId": "xyz"]], "lengthText": ["simpleText": "3:01"]]
        let page = FeedReader.page(JSON(["items": [["lockupViewModel": card], ["playlistVideoRenderer": row]]]), title: nil)
        #expect(page.videos.map(\.id) == ["abc", "xyz"])
        #expect(page.videos.allSatisfy { $0.isShort == isShort })
        #expect(page.videos.last?.publishedTimeText == "6 дней назад")
    }
}
