import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Channel avatars for cards")
struct ChannelAvatarTests {
    @Test func readsWebVideoRendererAvatar() {
        let renderer: [String: Any] = ["channelThumbnailSupportedRenderers": ["channelThumbnailWithLinkRenderer": [
            "thumbnail": ["thumbnails": [["url": "//yt3.ggpht.com/small"], ["url": "//yt3.ggpht.com/big"]]],
        ]]]
        #expect(VideoReader.avatar(JSON(renderer))?.absoluteString == "https://yt3.ggpht.com/big")
    }

    @Test func readsLockupAvatarViewModel() {
        let renderer: [String: Any] = ["metadata": ["lockupMetadataViewModel": ["image": ["decoratedAvatarViewModel": [
            "avatar": ["avatarViewModel": ["image": ["sources": [["url": "https://yt3.ggpht.com/a"]]]]],
        ]]]]]
        #expect(VideoReader.avatar(JSON(renderer))?.absoluteString == "https://yt3.ggpht.com/a")
    }

    @Test func missingAvatarIsNil() {
        #expect(VideoReader.avatar(JSON(["title": "x"])) == nil)
    }

    @Test func avatarsAreAskedSmall() {
        func small(_ address: String) -> String { ChannelReader.small(URL(string: address)!).absoluteString }
        #expect(small("https://yt3.ggpht.com/a=s900-c-k-c0x00ffffff-no-rj") == "https://yt3.ggpht.com/a=s176-c-k-c0x00ffffff-rj")
        #expect(small("https://yt3.ggpht.com/a") == "https://yt3.ggpht.com/a")
    }

    /// Обрыв сети не должен оставить букву вместо аватара до перезапуска.
    @Test func failureIsAskedAgain() async {
        let cache = ChannelAvatarCache(), url = URL(string: "https://yt3.ggpht.com/c")
        #expect(await cache.avatar(for: "UC1") { nil } == nil)
        #expect(await cache.avatar(for: "UC1") { url } == url)
    }

    @Test func cacheFetchesEachChannelOnce() async {
        let cache = ChannelAvatarCache()
        let counter = Counter()
        let url = URL(string: "https://yt3.ggpht.com/c")!
        async let a = cache.avatar(for: "UC1") { await counter.bump(); return url }
        async let b = cache.avatar(for: "UC1") { await counter.bump(); return url }
        let results = await [a, b]
        let again = await cache.avatar(for: "UC1") { await counter.bump(); return nil }
        #expect(results == [url, url])
        #expect(again == url)
        #expect(await counter.value == 1)
    }

    /// После перезапуска канал не спрашивается заново, после выхода из аккаунта не остаётся ничего.
    @Test func avatarsSurviveRestart() async {
        let file = URL.temporaryDirectory.appending(path: "avatars-\(UUID().uuidString).json")
        let url = URL(string: "https://yt3.ggpht.com/c"), first = ChannelAvatarCache(file: file)
        _ = await first.avatar(for: "UC1") { url }
        await first.save()
        let second = ChannelAvatarCache(file: file)
        #expect(await second.known("UC1") == url)
        await second.forgetAll()
        #expect(await ChannelAvatarCache(file: file).known("UC1") == nil)
    }

    @Test func avatarSurvivesCodableCache() throws {
        var video = Video(id: "v", title: "t", channelTitle: "c")
        video.channelAvatarURL = URL(string: "https://yt3.ggpht.com/z")
        let decoded = try JSONDecoder().decode(Video.self, from: JSONEncoder().encode(video))
        #expect(decoded.channelAvatarURL == video.channelAvatarURL)
        let old = try JSONDecoder().decode(Video.self, from: Data(#"{"id":"v","title":"t","channelTitle":"c","isLive":false,"isUpcoming":false,"isShort":false,"hasPortraitThumbnail":false,"badges":[]}"#.utf8))
        #expect(old.channelAvatarURL == nil)
    }
}

private actor Counter {
    var value = 0
    func bump() { value += 1 }
}

@Suite("Search channel results")
struct SearchChannelParserTests {
    @Test func readsChannelRenderers() {
        let json: [String: Any] = ["contents": ["twoColumnSearchResultsRenderer": ["primaryContents": ["sectionListRenderer": ["contents": [
            ["itemSectionRenderer": ["contents": [
                ["channelRenderer": [
                    "channelId": "UC1",
                    "title": ["simpleText": "Канал"],
                    "thumbnail": ["thumbnails": [["url": "//yt3.ggpht.com/x"]]],
                    "subscriberCountText": ["simpleText": "@kanal"],
                    "videoCountText": ["simpleText": "1,2 млн подписчиков"],
                ]],
                ["videoRenderer": ["videoId": "v1"]],
                ["channelRenderer": ["channelId": "UC1", "title": ["simpleText": "дубль"]]],
            ]]],
        ]]]]]]
        let channels = ChannelReader.found(JSON(json))
        #expect(channels.map(\.id) == ["UC1"])
        #expect(channels.first?.title == "Канал")
        #expect(channels.first?.thumbnailURL?.absoluteString == "https://yt3.ggpht.com/x")
        #expect(channels.first?.subscriberCount == "@kanal • 1,2 млн подписчиков")
    }
}
