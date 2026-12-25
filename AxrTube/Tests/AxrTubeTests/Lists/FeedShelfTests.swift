import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

/// Прошлая лента видна сразу после запуска, даже если YouTube не отвечает.
@Suite("Ленты прошлого раза") @MainActor
struct FeedShelfTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "axr-feeds-\(UUID().uuidString)")
    private let catalog = CatalogStub()
    /// Вход сохранён, а ключ ещё не обновился: так бывает при запуске без связи.
    private let keyless = AuthSessionSnapshot(generation: 1, phase: .signedIn, accessToken: nil, sapisid: nil)

    private func shelf() -> FeedShelf { FeedShelf(root: root) }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(done())
    }

    private func fillHome(_ ids: String..., as snapshot: AuthSessionSnapshot = .entered(1)) async throws {
        catalog.pages["home"] = VideoGroup(videos: ids.map { .named($0) })
        let home = YouTubeHomeFeedModel(api: catalog, shelf: shelf())
        await home.applyAuthSnapshot(snapshot)
        try await until { home.loadedAt != nil }
        // Чтение встаёт в очередь за записью, поэтому файл к этому времени на месте.
        _ = await shelf().videos("home-all", of: .init(snapshot))
        try await Task.sleep(for: .milliseconds(50))
    }

    @Test func homeOpensWithoutNetwork() async throws {
        try await fillHome("A", "B")
        catalog.failure = URLError(.timedOut)
        let home = YouTubeHomeFeedModel(api: catalog, shelf: shelf())
        await home.applyAuthSnapshot(.entered(1))
        #expect(home.videos.map(\.id) == ["A", "B"] && home.showsSaved)
        try await until { !home.isLoading }
        #expect(home.videos.count == 2 && home.errorMessage != nil)
    }

    @Test func freshFeedWaitsWhileSavedIsBrowsed() async throws {
        try await fillHome("A")
        catalog.pages["home"] = .of("C")
        catalog.delays["home"] = .milliseconds(60)
        let home = YouTubeHomeFeedModel(api: catalog, shelf: shelf())
        await home.applyAuthSnapshot(.entered(1))
        home.isBrowsing = true
        try await until { !home.isLoading }
        #expect(home.videos.map(\.id) == ["A"])
        home.isBrowsing = false
        #expect(home.videos.map(\.id) == ["C"] && !home.showsSaved)
    }

    @Test func savedFeedIsNotReplacedByGuestOneUntilKeyArrives() async throws {
        try await fillHome("A")
        let before = catalog.asked.count
        let home = YouTubeHomeFeedModel(api: catalog, shelf: shelf())
        await home.applyAuthSnapshot(keyless)
        #expect(home.videos.map(\.id) == ["A"] && catalog.asked.count == before)
        catalog.pages["home"] = .of("N")
        await home.applyAuthSnapshot(.entered(2))
        try await until { home.loadedAt != nil }
        #expect(home.videos.map(\.id) == ["N"])
    }

    @Test func accountFeedIsNeverShownToGuest() async throws {
        try await fillHome("A")
        catalog.failure = URLError(.timedOut)
        let home = YouTubeHomeFeedModel(api: catalog, shelf: shelf())
        await home.applyAuthSnapshot(.signedOut(generation: 1))
        #expect(home.videos.isEmpty)
    }

    @Test func leavingErasesAndLateAnswerIsDropped() async throws {
        let shelf = shelf(), owner = FeedShelf.Owner(.entered(1)), old = shelf.currentEpoch
        shelf.save([.named("A")], as: "history", of: owner, epoch: old)
        #expect(await shelf.videos("history", of: owner).count == 1)
        shelf.forgetEverything()
        shelf.save([.named("B")], as: "history", of: owner, epoch: old)
        #expect(await shelf.videos("history", of: owner).isEmpty)
    }

    @Test func historyOpensFromShelfAndDisabledHistoryIsErased() async throws {
        catalog.pages["history"] = .of("H")
        let first = FeedModel(.history, catalog: catalog, shelf: shelf())
        await first.open(as: .entered(1))
        try await until { !first.videos.isEmpty }
        try await Task.sleep(for: .milliseconds(50))

        catalog.failure = URLError(.timedOut)
        let second = FeedModel(.history, catalog: catalog, shelf: shelf())
        await second.open(as: .entered(1))
        #expect(second.videos.map(\.id) == ["H"] && second.showsSaved)
        second.isAllowed = false
        #expect(second.videos.isEmpty)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await shelf().videos("history", of: .init(.entered(1))).isEmpty)
    }

    @Test func moviesAndOneTimeCodesAreNotKept() async throws {
        var movie = Video.named("M"), plain = Video.named("P")
        movie.isMovie = true
        plain.notInterestedToken = "код"
        let shelf = shelf(), owner = FeedShelf.Owner(.entered(1))
        shelf.save([movie, plain], as: "home-all", of: owner, epoch: shelf.currentEpoch)
        let kept = await shelf.videos("home-all", of: owner)
        #expect(kept.map(\.id) == ["P"] && kept.first?.notInterestedToken == nil)
    }
}
