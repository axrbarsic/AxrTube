import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Поиск")
struct SearchModelTests {
    let catalog = CatalogStub()
    let store = SearchHistoryStore(suiteName: UUID().uuidString)

    private func found(_ query: String) async -> SearchModel {
        let model = SearchModel(catalog: catalog, history: store)
        model.search(for: query)
        await eventually { !model.isLoading }
        return model
    }

    @Test func resultsKeepYouTubeOrderAcrossPagesAndDates() async {
        let (a, b, c) = (UUID().uuidString, UUID().uuidString, UUID().uuidString)
        catalog.pages = ["search:кот": .of(a, b, a, next: "1"), "search:кот>1": .of(b, c, next: "1")]
        catalog.dates = [a: .init(timeIntervalSince1970: 10), b: .init(timeIntervalSince1970: 20), c: .init(timeIntervalSince1970: 30)]
        let model = await found("  кот ")
        #expect(model.results.map(\.id) == [a, b] && model.activeQuery == "кот" && model.query == "кот")
        model.loadMore()
        await eventually { model.results.count == 3 && model.results.allSatisfy { $0.publishedAt != nil } }
        #expect(model.results.map(\.id) == [a, b, c])
        #expect(!model.canLoadMore)
        #expect(catalog.asked == ["search:кот", "search:кот>1"])
    }

    @Test func blankQueryAsksNothing() async {
        let model = await found("   ")
        await model.refresh()
        #expect(model.activeQuery == nil && catalog.asked.isEmpty)
    }

    @Test func filterStartsOverButRefreshKeepsResults() async {
        catalog.pages = ["search:x": .of("a", next: "1"), "search:x:viewCount": .of("b")]
        let model = await found("x")
        await model.refresh()
        #expect(model.results.map(\.id) == ["a"] && model.canLoadMore)
        model.apply(SearchFilter(sortOrder: .viewCount))
        #expect(model.results.isEmpty)
        await eventually { !model.isLoading }
        #expect(model.results.map(\.id) == ["b"] && !model.canLoadMore)
        #expect(await store.all.map(\.query) == ["x"])
    }

    @Test func leavingForgetsResultsFilterAndPages() async {
        catalog.pages["search:x"] = .of("a", next: "1")
        let model = await found("x")
        model.apply(SearchFilter(sortOrder: .viewCount))
        model.leave()
        model.loadMore()
        #expect(model.query.isEmpty && model.activeQuery == nil && model.results.isEmpty && model.filter.isDefault)
        #expect(!model.isLoading && !model.canLoadMore)
    }

    @Test func failureIsShownAndRefreshRecovers() async {
        catalog.failure = URLError(.badServerResponse)
        let model = await found("x")
        #expect(model.error != nil)
        catalog.failure = nil
        catalog.pages["search:x"] = .of("a")
        await model.refresh()
        #expect(model.error == nil && model.results.map(\.id) == ["a"])
    }

    @Test func suggestionsFollowTheText() async {
        catalog.hints["ко"] = ["кот", "корова"]
        let model = SearchModel(catalog: catalog, history: store)
        model.query = "ко"
        await model.suggest()
        #expect(model.suggestions == ["кот", "корова"])
        model.query = ""
        await model.suggest()
        #expect(model.suggestions.isEmpty)
    }

    @Test func recentQueriesAreFilteredAndForgotten() async {
        catalog.pages["search:Кот"] = .of("a")
        let model = await found("Кот")
        model.search(for: "дом")
        await eventually { model.leave(); return model.recent.count == 2 }
        model.query = "кО"
        #expect(model.recent.map(\.query) == ["Кот"])
        model.forget(model.recent[0])
        await eventually { model.recent.isEmpty }
        model.forgetAll()
        model.query = ""
        await eventually { model.recent.isEmpty }
        #expect(await store.all.isEmpty)
    }
}

@MainActor @Suite("Канал и плейлист")
struct ChannelAndPlaylistTests {
    let catalog = CatalogStub()

    @Test func returningToAChannelDoesNotReloadIt() async {
        catalog.pages = ["channel:C": VideoGroup(videos: [.named("a", at: 1), .named("b", at: 2)], nextPageToken: "1"),
                         "channel:C>1": VideoGroup(videos: [.named("c", at: 3)], nextPageToken: "1")]
        let model = ChannelPageModel(catalog: catalog)
        model.open("C")
        await eventually { !model.isLoading }
        model.open("C")
        #expect(model.videos.map(\.id) == ["b", "a"] && model.channel?.id == "C")
        model.loadMore()
        await eventually { !model.isLoading }
        model.loadMore()
        #expect(model.videos.map(\.id) == ["c", "b", "a"])
        #expect(catalog.asked == ["channel:C", "channel:C>1"])
        catalog.failure = URLError(.badServerResponse)
        await model.refresh()
        #expect(model.videos.count == 3 && model.error != nil)
        model.open("D")
        #expect(model.channel == nil && model.videos.isEmpty)
    }

    @Test func playlistKeepsRepeatedVideosAtTheirPlaces() async {
        catalog.pages = ["playlist:P": .of("a", "gone", next: "1"), "playlist:P>1": .of("a", next: "1")]
        let model = PlaylistModel(id: "P", catalog: catalog)
        model.open()
        await eventually { !model.isLoading }
        NotificationCenter.default.post(name: .hideVideoFromFeed, object: nil, userInfo: ["videoId": "gone"])
        model.loadMore()
        await eventually { !model.isLoading }
        #expect(model.videos.map(\.id) == ["a", "a"] && model.videos.map(\.playlistIndex) == [0, 2])
        #expect(model.videos.allSatisfy { $0.playlistId == "P" } && !model.canLoadMore)
        model.open()
        #expect(!model.isLoading)
    }

    @Test func retryContinuesWhereItFailed() async {
        catalog.pages = ["playlist:P": .of("a", next: "1"), "playlist:P>1": .of("b")]
        let model = PlaylistModel(id: "P", catalog: catalog)
        await model.refresh()
        catalog.failure = URLError(.badServerResponse)
        model.loadMore()
        await eventually { !model.isLoading }
        #expect(model.error != nil && model.videos.count == 1)
        catalog.failure = nil
        model.retry()
        await eventually { !model.isLoading }
        #expect(model.videos.map(\.id) == ["a", "b"])
    }

    @Test func queueComesFromTheDeviceAndIsReadAgain() async {
        let queue = CurrentQueueStore(suiteName: UUID().uuidString)
        await queue.append(.named("a"))
        let model = PlaylistModel(id: CurrentQueueStore.playlistID, catalog: catalog, queue: queue)
        await model.refresh()
        await queue.append(.named("b"))
        model.open()
        await eventually { model.videos.count == 2 }
        #expect(model.videos.map(\.playlistIndex) == [0, 1] && catalog.asked.isEmpty)
    }
}
