import Foundation
import Testing
@testable import AxrModels
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("RSS-ленты") @MainActor struct RSSFeedsModelTests {
    private let store = RSSFeedStore(suiteName: "rss-test-\(UUID().uuidString)")
    private static func link(_ letter: String) -> String { "youtube.com/channel/UC" + String(repeating: letter, count: 22) }

    private nonisolated static func feed(_ url: URL, _ day: TimeInterval) -> ChannelFeed {
        var video = Video(id: "\(url.absoluteString.suffix(1))\(Int(day))", title: "Ролик", channelTitle: "")
        video.publishedAt = Date(timeIntervalSince1970: day * 86_400)
        return ChannelFeed(title: "Канал \(url.absoluteString.suffix(1))", videos: [video])
    }

    @Test func mergesChannelsNewestFirst() async throws {
        let model = RSSFeedsModel(store: store) { Self.feed($0, $0.absoluteString.hasSuffix("a") ? 10_000 : 20_000) }
        try await model.add(Self.link("a"))
        try await model.add("https://www." + Self.link("b"))
        #expect(Set(model.feeds.map(\.title)) == ["Канал a", "Канал b"])
        #expect(model.videos.map(\.id) == ["b20000", "a10000"])

        await model.setActive(try #require(model.feeds.first { $0.title == "Канал b" }), to: false)
        #expect(model.videos.map(\.id) == ["a10000"])
        for feed in model.feeds { await model.remove(feed) }
        #expect(model.feeds.isEmpty && model.videos.isEmpty)
    }

    @Test func badLinksAreExplained() async throws {
        let model = RSSFeedsModel(store: store) { url in
            if url.absoluteString.hasSuffix("z") { throw URLError(.badServerResponse) }
            return Self.feed(url, 10_000)
        }
        await #expect(throws: RSSFeedsModel.AddingProblem.notChannelLink) { try await model.add("https://example.com/feed") }
        await #expect(throws: RSSFeedsModel.AddingProblem.noAnswer) { try await model.add(Self.link("z")) }
        try await model.add(Self.link("a"))
        await #expect(throws: RSSFeedsModel.AddingProblem.alreadyAdded) { try await model.add(Self.link("a")) }
    }

    @Test func oneBrokenFeedDoesNotHideOthers() async throws {
        for letter in ["a", "z"] {
            await store.add(RSSFeedInfo(title: letter, feedURL: URL(string: "https://e.x/\(letter)")!))
        }
        let model = RSSFeedsModel(store: store) { url in
            if url.absoluteString.hasSuffix("z") { throw URLError(.timedOut) }
            return Self.feed(url, 10_000)
        }
        await model.load()
        #expect(model.videos.count == 1 && model.error != nil && !model.isLoading)
    }
}

@Suite("Ссылки приложения") struct AppLinkTests {
    @Test func acceptsOnlyVideoLinks() throws {
        let link = try #require(AppLink.video("dQw4w9WgXcQ"))
        #expect(AppLink.videoID(in: link) == "dQw4w9WgXcQ")
        for (text, id) in ["AXRTUBE://video/dQw4w9WgXcQ": "dQw4w9WgXcQ", "https://video/dQw4w9WgXcQ": nil,
                           "axrtube://video/short": nil, "axrtube://video/dQw4w9WgXcQ/x": nil, "axrtube://share/dQw4w9WgXcQ": nil] {
            #expect(AppLink.videoID(in: try #require(URL(string: text))) == id)
        }
    }
}
