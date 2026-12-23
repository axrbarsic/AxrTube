import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Новинки подписок заранее", .serialized) @MainActor struct FreshDownloadsTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let cache: StreamSegmentCache
    private let library: PinnedStreamLibrary

    init() {
        cache = StreamSegmentCache(root: root.appendingPathComponent("c"), pinnedRoot: root.appendingPathComponent("p"))
        library = PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache)
    }

    private func video(_ id: String, _ age: String? = "2 часа назад", channel: String = "UC", length: Double? = 1800, live: Bool = false) -> Video {
        Video(id: id, title: id, channelTitle: channel, channelId: channel, duration: length, publishedTimeText: age,
              isLive: live, isShort: id.hasPrefix("s"))
    }

    @Test func takesOnlyFreshOrdinaryVideos() {
        let feed = [video("a"), video("s1"), video("live", live: true), video("premiere", length: nil), video("old", "2 недели назад"),
                    video("undated", nil), video("long", length: 9 * 3600), video("seen"), video("skipped", channel: "UX"), video("a")]
        let chosen = FreshVideoPick.choose(from: feed, handled: ["seen"], skippedChannels: ["UX"], kept: 0)
        #expect(chosen.map(\.id) == ["a"])
    }

    @Test func limitsAreGenerousButReal() {
        let one = (0..<30).map { video("v\($0)") }, many = (0..<300).map { video("m\($0)", channel: "C\($0)") }
        #expect(FreshVideoPick.choose(from: one, handled: [], skippedChannels: [], kept: 0).count == 10)
        #expect(FreshVideoPick.choose(from: many, handled: [], skippedChannels: [], kept: 0).count == 150)
        #expect(FreshVideoPick.choose(from: many, handled: [], skippedChannels: [], kept: 140).count == 10)
    }

    @Test func askedDownloadsGoFirstAndNewsWaitsForFreeNetwork() async {
        await library.pin(video("asked"), progress: 0, isComplete: false, light: true)
        await library.pin(video("news"), progress: 0, isComplete: false, light: true, fromNews: true)
        #expect(library.pendingInOrder(onlyLight: true, onMobileNetwork: false) == ["asked", "news"])
        #expect(library.pendingInOrder(onlyLight: true, onMobileNetwork: true) == ["asked"])
        #expect(PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache).news.map(\.videoId) == ["news"])
    }

    /// Телефон ушёл с Wi-Fi посреди очереди: за новинку не должно быть ни одного запроса.
    @Test(arguments: [true, false]) func mobileNetworkStopsNews(isNews: Bool) async throws {
        let origin = StreamTestOrigin()
        defer { origin.close() }
        let proxy = HLSCachingProxy(cache: cache, configuration: origin.configuration, estimateKey: "t.\(UUID())", policy: { .combat })
        let completer = PinnedStreamCompleter(cache: cache, proxy: proxy, configuration: origin.configuration, network: { (true, true) })
        let asked = TestCount()
        await completer.setLightResolver { _, _ in await asked.add(); return [] }
        await library.pin(video("n"), progress: 0, isComplete: false, light: true, fromNews: isNews)
        let pin = try #require(await cache.pinGeneration("n"))
        let outcome = await completer.completeLight("n", pin: pin) { _, _, _, _ in }
        #expect(outcome == (isNews ? .deferred : .failed))
        #expect((await asked.value > 0) != isNews)
    }

    @Test func unavailableVideoIsAskedLessAndLess() {
        #expect([1, 2, 3, 20].map { PinnedStreamCompleter.pause(afterFailures: $0) } == [60, 120, 240, 3600])
    }

    @Test func heardAndOldNewsLeaveButAskedStays() async {
        for id in ["heard", "playing", "fresh"] { await library.pin(video(id), progress: 0, isComplete: false, light: true, fromNews: true) }
        await library.pin(video("mine"), progress: 0, isComplete: false, light: true)
        for id in ["heard", "playing", "mine"] { library.markWatched(id) }
        #expect(library.staleNews(playing: "playing").isEmpty)
        #expect(library.staleNews(playing: "playing", now: Date().addingTimeInterval(7200)) == ["heard"])
        #expect(Set(library.staleNews(playing: nil, now: Date().addingTimeInterval(8 * 86_400))) == ["heard", "playing", "fresh"])
    }

    @Test func savingNewsMakesItOrdinary() async {
        for id in ["sound", "picture"] { await library.pin(video(id), progress: 0, isComplete: false, light: true, fromNews: true) }
        await library.adopt("sound", audioOnly: true, light: true)
        await library.adopt("picture", audioOnly: false, light: false)
        #expect(library.news.isEmpty && library.entry("sound")?.isLightAudio == true)
        #expect(library.entry("picture")?.isAudioOnly == false && library.entry("picture")?.isLightAudio == false)
        #expect(await cache.named(video: "picture", name: PinnedStreamLibrary.audioOnlyMarker) == Data("0".utf8))
    }

    @Test func paidNetworkOrSwitchedOffAsksNothing() async {
        let catalog = CatalogStub()
        catalog.pages["subscriptions"] = VideoGroup(videos: [video("a")])
        let service = SavedStreamService(library: library, defaults: defaults)
        var settings = AppSettings()
        await FreshDownloads(service: service, library: library, news: SubscriptionNews(defaults: defaults), defaults: defaults, isFree: { false }).run(catalog, settings: settings, as: .entered(1))
        settings.newsAutoDownload = false
        await FreshDownloads(service: service, library: library, news: SubscriptionNews(defaults: defaults), defaults: defaults, isFree: { true }).run(catalog, settings: settings, as: .entered(1))
        #expect(catalog.asked.isEmpty && library.entries.isEmpty)
    }

    @Test func removedNewsDoesNotComeBack() async {
        let catalog = CatalogStub()
        catalog.pages["subscriptions"] = VideoGroup(videos: [video("a"), video("b", channel: "UZ")])
        let service = SavedStreamService(library: library, defaults: defaults)
        let downloads = FreshDownloads(service: service, library: library, news: SubscriptionNews(defaults: defaults), defaults: defaults, isFree: { true })
        await downloads.run(catalog, settings: AppSettings(), as: .entered(1))
        #expect(Set(library.news.map(\.videoId)) == ["a", "b"])
        #expect(!service.isSaved("a") && service.isNewsDownload("a"))
        await library.remove("a")
        await downloads.run(catalog, settings: AppSettings(), as: .entered(1), now: Date().addingTimeInterval(3600))
        #expect(library.news.map(\.videoId) == ["b"])
    }
}

private actor TestCount {
    private(set) var value = 0
    func add() { value += 1 }
}
