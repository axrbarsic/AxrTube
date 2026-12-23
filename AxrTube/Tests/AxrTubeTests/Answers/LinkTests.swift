import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

@Suite("Ссылки на ролики") struct LinkTests {
    private static let id = "dQw4w9WgXcQ"

    @Test(arguments: [
        "https://www.youtube.com/watch?v=\(id)", "http://www.youtube.com/watch?v=\(id)", "https://m.youtube.com/watch?v=\(id)&t=5",
        "https://youtu.be/\(id)?si=x", "https://www.youtube.com/shorts/\(id)", "https://www.youtube.com/v/\(id)",
        "youtube://watch?v=\(id)", "youtube://\(id)", "vnd.youtube://\(id)", "vnd.youtube:\(id)",
    ])
    func direct(address: String) throws {
        #expect(YouTubeLinkHandler.videoID(from: try #require(URL(string: address))) == Self.id)
    }

    @Test(arguments: [
        "https://vimeo.com/12345678901", "https://bit.ly/link", "https://www.youtube.com/feed/history",
        "https://www.youtube.com/watch?v=short", "https://www.youtube.com/watch?v=dQw4w9WgXc!",
    ])
    func notVideo(address: String) throws {
        #expect(YouTubeLinkHandler.videoID(from: try #require(URL(string: address))) == nil)
    }

    @Test(arguments: [
        #"<meta property="og:url" content="https://www.youtube.com/watch?v=ID">"#,
        #"<META content='https://www.youtube.com/watch?v=ID' property='og:url'>"#,
        #"<link rel="canonical" href="https://www.youtube.com/watch?v=ID">"#,
        #"<link href="https://www.youtube.com/watch?a=1&amp;v=ID" rel="canonical">"#,
        #"<a class="x" href="https://youtu.be/ID">Смотреть</a>"#,
        #"<script type="application/ld+json">{"url":"https:\/\/www.youtube.com\/watch?v=ID"}</script>"#,
        #"<iframe src="https://www.youtube.com/embed/ID?rel=0"></iframe>"#,
        #"<iframe src="https://www.youtube-nocookie.com/embed/ID"></iframe>"#,
    ])
    func onPage(html: String) throws {
        let page = html.replacing("ID", with: Self.id)
        #expect(PageLinkFinder.videoURL(in: page).flatMap(YouTubeLinkHandler.videoID) == Self.id)
    }

    @Test(arguments: [
        "", "<p>Ничего</p>", #"<a href="https://example.com/watch?v=dQw4w9WgXcQ">x</a>"#,
        #"<a href="https://youtube.com@evil.example/watch?v=dQw4w9WgXcQ">x</a>"#,
        #"<iframe src="https://evil.example/embed/dQw4w9WgXcQ"></iframe>"#,
    ])
    func pageWithoutVideo(html: String) {
        #expect(PageLinkFinder.videoURL(in: html) == nil)
    }

    @Test func pageAddressGoesBeforeLinks() {
        let html = #"<a href="https://youtu.be/aaaaaaaaaaa">x</a><meta property="og:url" content="https://youtu.be/dQw4w9WgXcQ">"#
        #expect(PageLinkFinder.videoURL(in: html)?.absoluteString == "https://youtu.be/dQw4w9WgXcQ")
    }
}

@Suite("Открытая лента канала") struct ChannelFeedTests {
    private static func atom(_ entries: String, end: String = "</feed>") -> Data {
        Data(#"<feed xmlns:yt="yt" xmlns:media="m" xmlns="http://www.w3.org/2005/Atom"><author><name>Канал</name></author>\#(entries)\#(end)"#.utf8)
    }

    private static let entry = #"""
    <entry><yt:videoId>one</yt:videoId><title>Кот &amp; пёс</title><published>2026-03-01T10:00:00+00:00</published>
    <media:group><media:title>Другой</media:title><media:thumbnail url="https://i.ytimg.com/one.jpg"/>
    <media:community><media:statistics views="1234"/></media:community></media:group></entry>
    """#

    @Test func entry() throws {
        let feed = ChannelFeed(reading: Self.atom(Self.entry), channel: "UC1")
        let video = try #require(feed.videos.first)
        #expect(feed.isWhole && feed.title == "Канал" && feed.videos.count == 1)
        #expect((video.id, video.title, video.channelTitle, video.channelId) == ("one", "Кот & пёс", "Канал", "UC1"))
        #expect(video.viewCount == 1_234 && video.thumbnailURL?.lastPathComponent == "one.jpg")
        #expect(video.publishedAt == Date(timeIntervalSince1970: 1_772_359_200))
    }

    /// Обрыв не должен вытеснить прежний хороший список.
    @Test func brokenFeedIsNotWhole() throws {
        let cut = Self.atom(Self.entry + "<entry>", end: "")
        #expect(ChannelFeed(reading: cut, channel: "UC1").videos.count == 1)
        for bad in [cut, Self.atom("<entry/>"), Data("<html/>".utf8), Data("<feed/>".utf8), Data()] {
            #expect(throws: LocalSubscriptionFeedIssue.invalidFeed) { try ChannelFeed.whole(bad, channel: "UC1") }
        }
        #expect(try ChannelFeed.whole(Self.atom(""), channel: "UC1").videos.isEmpty)
    }

    @Test(arguments: [
        ("UCabc", ChannelFeed.Kind.uploads, "playlist_id=UUabc"), ("UCabc", .shorts, "playlist_id=UUSHabc"),
        ("UCabc", .channel, "channel_id=UCabc"), ("PLx", .uploads, "playlist_id=PLx"),
    ])
    func address(channel: String, kind: ChannelFeed.Kind, query: String) {
        #expect(ChannelFeed.address(channel, kind).query() == query)
    }
}
