import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Ленты аккаунта")
struct FeedModelTests {
    let catalog = CatalogStub()

    private func opened(_ kind: FeedModel.Kind) async -> FeedModel {
        let feed = FeedModel(kind, catalog: catalog)
        await feed.open(as: .entered(1))
        await eventually { !feed.isLoading }
        return feed
    }

    private func more(_ feed: FeedModel) async {
        feed.loadMore()
        await eventually { !feed.isLoadingMore }
    }

    @Test func openingLoadsOnceAndDropsRepeats() async {
        catalog.pages["history"] = .of("b", "a", "b", next: "1")
        let feed = await opened(.history)
        await feed.open(as: .entered(1))
        #expect(feed.videos.map(\.id) == ["b", "a"])
        #expect(catalog.asked == ["history"])
        #expect(feed.canLoadMore)
    }

    @Test func subscriptionsStartNewestFirstAndPagesAreOnlyAppended() async {
        catalog.pages["subscriptions"] = VideoGroup(videos: [.named("old", at: 10), .named("new", at: 30)], nextPageToken: "1")
        catalog.pages["subscriptions>1"] = VideoGroup(videos: [.named("late", at: 50), .named("old", at: 10)])
        let feed = await opened(.subscriptions)
        #expect(feed.videos.map(\.id) == ["new", "old"])
        await more(feed)
        #expect(feed.videos.map(\.id) == ["new", "old", "late"])
        #expect(!feed.hasMore)
    }

    @Test func pagesWithNothingToShowAreSkipped() async {
        catalog.pages["history"] = .of("a", next: "1")
        catalog.pages["history>1"] = .of("s1", next: "2")
        catalog.pages["history>2"] = .of("a", next: "3")
        catalog.pages["history>3"] = .of("b", next: "4")
        let feed = await opened(.history)
        await more(feed)
        #expect(feed.videos.map(\.id) == ["a", "s1", "b"])
        #expect(feed.canLoadMore)
    }

    @Test func aFeedThatOnlyRepeatsItselfEnds() async {
        catalog.pages["shorts"] = .of("s1", next: "1")
        for page in 1...9 { catalog.pages["shorts>\(page)"] = .of("s1", next: "\(page + 1)") }
        let feed = await opened(.shorts)
        await more(feed)
        #expect(!feed.hasMore)
        #expect(catalog.asked.count == 6)
    }

    @Test func usedPageCodeIsNotRequestedAgain() async {
        catalog.pages["history"] = .of("a", next: "1")
        catalog.pages["history>1"] = .of("b", next: "2")
        catalog.pages["history>2"] = .of("c", next: "1")
        let feed = await opened(.history)
        await more(feed)
        await more(feed)
        #expect(feed.videos.map(\.id) == ["a", "b", "c"])
        #expect(!feed.hasMore)
    }

    @Test func failedRefreshKeepsVideosAndPlaceInTheList() async {
        catalog.pages["subscriptions"] = .of("a", next: "1")
        let feed = await opened(.subscriptions)
        catalog.failure = URLError(.badServerResponse)
        await feed.refresh()
        #expect(feed.videos.map(\.id) == ["a"])
        #expect(feed.error != nil && feed.canLoadMore)
        catalog.failure = nil
        await feed.refresh()
        #expect(feed.error == nil)
    }

    @Test func lateAnswerDoesNotReplaceANewerOne() async {
        catalog.pages["history"] = .of("old")
        catalog.delays["history"] = .milliseconds(150)
        let feed = FeedModel(.history, catalog: catalog)
        await feed.open(as: .entered(1))
        await eventually { catalog.asked.count == 1 }
        catalog.pages["history"] = .of("new")
        await feed.refresh()
        try? await Task.sleep(for: .milliseconds(250))
        #expect(feed.videos.map(\.id) == ["new"])
        #expect(!feed.isLoading)
    }

    @Test func signingOutErasesPrivateFeedAtOnce() async {
        catalog.pages["history"] = .of("a", next: "1")
        let feed = await opened(.history)
        await feed.open(as: .signedOut(generation: 2))
        #expect(feed.videos.isEmpty && !feed.hasMore && !feed.isLoading)
        await feed.refresh()
        #expect(catalog.asked == ["history"])
        // Устаревшее состояние аккаунта не возвращает ленту.
        await feed.open(as: .entered(1))
        #expect(feed.videos.isEmpty)
    }

    @Test func disabledHistoryIsNeitherAskedNorShown() async {
        catalog.pages["history"] = .of("a")
        let feed = FeedModel(.history, catalog: catalog)
        feed.isAllowed = false
        await feed.open(as: .entered(1))
        await feed.refresh()
        #expect(catalog.asked.isEmpty)
        feed.isAllowed = true
        await feed.open(as: .entered(1))
        await eventually { !feed.videos.isEmpty }
        feed.isAllowed = false
        #expect(feed.videos.isEmpty)
    }

    @Test func playlistsBecomeCardsThatOpenThemselves() async {
        catalog.lists = [PlaylistInfo(id: "PL", title: "Музыка", videoCount: 3)]
        let feed = await opened(.playlists)
        #expect(feed.videos.first?.playlistId == "PL" && feed.videos.first?.id == "PL")
    }

    @Test func hiddenVideoLeavesEveryOpenList() async {
        catalog.pages = ["history": .of("unwanted", "kept"), "search:x": .of("unwanted", "kept"), "channel:C": .of("unwanted", "kept"), "playlist:P": .of("unwanted", "kept")]
        let feed = await opened(.history)
        let search = SearchModel(catalog: catalog, history: SearchHistoryStore(suiteName: UUID().uuidString))
        let channel = ChannelPageModel(catalog: catalog), playlist = PlaylistModel(id: "P", catalog: catalog)
        search.search(for: "x"); channel.open("C"); playlist.open()
        await eventually { search.results.count == 2 && channel.videos.count == 2 && playlist.videos.count == 2 }
        NotificationCenter.default.post(name: .hideVideoFromFeed, object: nil, userInfo: ["videoId": "unwanted"])
        for list in [feed.videos, search.results, channel.videos, playlist.videos] { #expect(list.map(\.id) == ["kept"]) }
    }

    @Test func slowServerIsCutOff() async {
        await #expect(throws: URLError.self) {
            try await within(.milliseconds(20)) { try await Task.sleep(for: .seconds(5)) }
        }
    }
}

@MainActor @Suite("Список подписок")
struct FollowedChannelsTests {
    let known = KnownSubscriptions(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    let catalog = CatalogStub()
    let picture = URL(string: "https://yt3.ggpht.com/a")!

    @Test func accountChannelsAreSortedAndGetPictures() async {
        catalog.followed = [Channel(id: "2", title: "Яблоко"), Channel(id: "1", title: "альфа"), Channel(id: "1", title: "")]
        catalog.avatars["2"] = picture
        let model = FollowedChannelsModel(catalog: catalog, known: known)
        await model.open(as: .entered(1))
        await eventually { model.channels.last?.thumbnailURL != nil }
        #expect(model.channels.map(\.id) == ["1", "2"])
        // Обновление без картинок не гасит уже найденные.
        catalog.avatars = [:]
        await model.refresh()
        #expect(model.channels.last?.thumbnailURL == picture)
    }

    @Test func guestSeesChannelsOfThisDeviceIncludingNewOnes() async {
        let store = LocalSubscriptionStore(suiteName: UUID().uuidString)
        let model = FollowedChannelsModel(catalog: catalog, store: store, known: known)
        await model.open(as: .signedOut(generation: 1))
        await eventually { model.isLoaded && !model.isLoading }
        #expect(model.channels.isEmpty)
        await store.follow(LocalChannel(id: "1", title: "А"))
        await model.open(as: .signedOut(generation: 1))
        await eventually { !model.channels.isEmpty }
        #expect(catalog.asked.isEmpty)
        await model.open(as: .entered(2))
        await eventually { catalog.asked == ["followed"] && !model.isLoading }
        #expect(model.channels.isEmpty)
    }
}
