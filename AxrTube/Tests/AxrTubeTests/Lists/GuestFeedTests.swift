import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Лента подписок гостя")
struct GuestFeedTests {
    private let store = LocalSubscriptionStore(suiteName: UUID().uuidString)
    private let catalog = CatalogStub()
    private let clock = Clock()
    private let cache: LocalSubscriptionFeedCache

    init() { cache = LocalSubscriptionFeedCache(now: { [clock] in clock.now }) }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Date(timeIntervalSince1970: 1_800_000_000)
        var now: Date { lock.withLock { value } }
        func skip(_ seconds: Double) { lock.withLock { value += seconds } }
    }

    private actor Meter {
        private var active = 0
        private(set) var peak = 0
        func visit() async {
            active += 1
            peak = max(peak, active)
            try? await Task.sleep(for: .milliseconds(5))
            active -= 1
        }
    }

    private func follow(_ ids: String...) async {
        for id in ids { await store.follow(LocalChannel(id: id, title: id)) }
    }

    private func atom(_ ids: String...) -> Data {
        let entries = ids.map { "<entry><yt:videoId>\($0)</yt:videoId><title>\($0)</title><author><name>К</name></author></entry>" }
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns="http://www.w3.org/2005/Atom"><title>К</title>\(entries.joined())</feed>
        """.utf8)
    }

    /// Отвечает только по перечисленным адресам, остальное — «нет сети».
    private func service(_ answers: [URL: Data] = [:]) -> LocalSubscriptionFeedService {
        LocalSubscriptionFeedService { request in
            guard let answer = request.url.flatMap({ answers[$0] }) else { throw URLError(.notConnectedToInternet) }
            return answer
        }
    }

    private func load(_ service: LocalSubscriptionFeedService, force: Bool = false) async throws -> LocalSubscriptionSnapshot {
        try await service.load(store: store, cache: cache, api: catalog, forceRefresh: force)
    }

    @Test func freshChannelsAreNotRequestedAndRepeatsAreDropped() async throws {
        #expect(try await load(service()).videos.isEmpty)
        await follow("1", "2")
        await cache.store(videos: [.named("old", at: 1), .named("new", at: 2)], for: "1")
        await cache.store(videos: [.named("old", at: 1)], for: "2")
        #expect(try await load(service()).videos.map(\.id) == ["old", "new"])
        #expect(catalog.asked.isEmpty)
    }

    @Test func channelPageHelpsWhenRSSFails() async throws {
        await follow("1")
        catalog.pages["channel:1"] = .of("a")
        #expect(try await load(service()).videos.map(\.id) == ["a"])
    }

    @Test func shortsAreMarkedOnlyWhenTheirFeedAnswers() async throws {
        let id = "UCtest1111111111111111111"
        await follow(id)
        let uploads = [ChannelFeed.address(id): atom("a", "b")]
        #expect(try await load(service(uploads)).videos.map(\.isShort) == [false, false])
        let both = uploads.merging([ChannelFeed.address(id, .shorts): atom("b")]) { $1 }
        #expect(try await load(service(both), force: true).videos.map(\.isShort) == [false, true])
    }

    @Test func pullToRefreshIgnoresEveryCache() async throws {
        await follow("1")
        await cache.store(videos: [.named("old")], for: "1")
        let answer = atom("new")
        let service = LocalSubscriptionFeedService { request in
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            return answer
        }
        #expect(try await load(service).videos.map(\.id) == ["old"])
        #expect(try await load(service, force: true).videos.map(\.id) == ["new"])
        #expect(await cache.videos(for: "1")?.map(\.id) == ["new"])
    }

    @Test func brokenChannelKeepsItsVideosAndDoesNotHarmOthers() async throws {
        await follow("good", "empty", "bad", "offline")
        for id in ["good", "empty", "bad", "offline"] { await cache.store(videos: [.named(id)], for: id) }
        clock.skip(3600)
        catalog.failure = URLError(.notConnectedToInternet)
        let snapshot = try await load(service([
            ChannelFeed.address("good"): atom("fresh"), ChannelFeed.address("empty"): atom(),
            ChannelFeed.address("bad"): Data("<html>ошибка</html>".utf8),
        ]))
        #expect(Set(snapshot.videos.map(\.id)) == ["fresh", "bad", "offline"])
        #expect(snapshot.failures == ["bad": .invalidFeed, "offline": .unavailable])
        #expect(await cache.videos(for: "bad") == nil, "неудача не продлевает срок")
        #expect(await cache.videos(for: "empty")?.isEmpty == true)
        #expect(!catalog.asked.contains("channel:empty"))
        #expect(try await load(service([ChannelFeed.address("bad"): atom("back")])).videos.contains { $0.id == "back" })
    }

    @Test func cancellationIsNotAnEmptyAnswer() async {
        await follow("1")
        await cache.store(videos: [.named("old")], for: "1")
        let service = LocalSubscriptionFeedService { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) { try await load(service, force: true) }
        #expect(catalog.asked.isEmpty)
        #expect(await cache.videos(for: "1")?.map(\.id) == ["old"])
    }

    @Test func lateAnswerCannotReplaceNewerOrReviveAnUnfollowedChannel() async {
        func attempt() async -> UUID? {
            if case .fetch(let id) = await cache.begin("1", force: true) { id } else { nil }
        }
        guard let older = await attempt(), let newer = await attempt() else { Issue.record("ожидался запрос"); return }
        #expect(await cache.commit([.named("new")], channel: "1", attempt: newer))
        #expect(await !cache.commit([], channel: "1", attempt: older))
        guard let last = await attempt() else { Issue.record("ожидался запрос"); return }
        await cache.retainChannels([])
        #expect(await !cache.commit([.named("new")], channel: "1", attempt: last))
        #expect(await cache.videos(for: "1") == nil)
    }

    @Test func hugeLibraryIsReadGraduallyAndOnlyFromRSS() async throws {
        for number in 0..<125 { await follow("\(number)") }
        let meter = Meter()
        let service = LocalSubscriptionFeedService { _ in
            await meter.visit()
            throw URLError(.notConnectedToInternet)
        }
        #expect(try await load(service, force: true).failures.count == 125)
        #expect(await meter.peak <= 2 * LocalSubscriptionFeedService.concurrentChannels)
        #expect(catalog.asked.isEmpty)
    }
}
