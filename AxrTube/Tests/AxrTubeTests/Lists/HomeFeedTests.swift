import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Главная")
struct HomeFeedTests {
    let catalog = CatalogStub()

    private func opened() async -> YouTubeHomeFeedModel {
        let home = YouTubeHomeFeedModel(api: catalog)
        await home.refresh()
        return home
    }

    private func more(_ home: YouTubeHomeFeedModel) async {
        home.loadMore()
        await eventually { !home.isLoadingMore }
    }

    @Test func keepsServiceOrderAndSeparatesShorts() async {
        catalog.pages["home"] = .of("c", "s1", "a", "c")
        let home = await opened()
        #expect(home.videos.map(\.id) == ["c", "s1", "a"])
        #expect(home.regularVideos.map(\.id) == ["c", "a"] && home.shorts.map(\.id) == ["s1"])
    }

    @Test func refreshReplacesEverythingAndStartsOver() async {
        catalog.pages = ["home": .of("a", next: "1"), "home>1": .of("b")]
        let home = await opened()
        await more(home)
        #expect(home.videos.map(\.id) == ["a", "b"] && !home.hasMore)
        catalog.pages["home"] = .of("x", next: "1")
        let before = home.replacementID
        await home.refresh()
        #expect(home.videos.map(\.id) == ["x"] && home.hasMore)
        #expect(home.replacementID == before + 1)
        #expect(catalog.asked == ["home", "home>1", "home"])
    }

    @Test func newerRefreshReleasesTheOldSpinnerAndWins() async {
        catalog.pages["home"] = .of("old")
        let home = await opened()
        catalog.pages["home"] = .of("late")
        catalog.delays["home"] = .milliseconds(300)
        var released = false
        Task { await home.refresh(); released = true }
        await eventually { catalog.asked.count == 2 }
        #expect(home.isLoading && home.videos.map(\.id) == ["old"])
        catalog.pages["home"] = .of("new")
        await home.refresh()
        await eventually { released }
        try? await Task.sleep(for: .milliseconds(400))
        #expect(home.videos.map(\.id) == ["new"])
    }

    @Test func failuresKeepTheFeedAndCanBeRetried() async {
        catalog.pages = ["home": .of("a", next: "1"), "home>1": .of("a", "b", next: "2"), "home>2": .of("c", next: "1")]
        let home = await opened()
        catalog.failure = URLError(.notConnectedToInternet)
        await more(home)
        #expect(home.didFailLoadingMore && home.hasMore)
        await home.refresh()
        #expect(home.videos.map(\.id) == ["a"] && home.errorMessage != nil)
        catalog.failure = nil
        await more(home)
        await more(home)
        #expect(home.videos.map(\.id) == ["a", "b", "c"])
        #expect(!home.hasMore, "по этому коду уже ходили")
    }

    @Test func staleFeedReloadsWithoutScrolling() async {
        catalog.pages["home"] = .of("a")
        let home = await opened()
        let before = home.replacementID, now = Date()
        home.refreshIfStale(threshold: 60, now: now)
        #expect(!home.isLoading)
        home.refreshIfStale(threshold: 60, now: now.addingTimeInterval(120))
        #expect(home.isLoading)
        await eventually { !home.isLoading }
        #expect(home.replacementID == before)
    }

    @Test func topicsArePagedToo() async {
        catalog.pages = ["home": .of("a"), "music": .of("m1", next: "1"), "music>1": .of("m2")]
        let home = await opened()
        home.select(.music)
        #expect(home.videos.isEmpty)
        await eventually { !home.isLoading }
        await more(home)
        #expect(home.videos.map(\.id) == ["m1", "m2"] && !home.hasMore)
    }

    @Test func everyTopicHasAFeed() {
        #expect(YouTubeHomeChip.allCases.filter { $0.feed == nil } == [.all])
    }
}
