import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

/// Кусок ответа YouTube, записанный прямо в тесте.
func json(_ text: String) -> JSON {
    JSON(try! JSONSerialization.jsonObject(with: Data(text.utf8)))
}

@Suite("Карточки роликов") struct CardTests {
    private func parsed(_ kind: String, _ card: String) -> Video? {
        FeedReader.page(json(#"{"contents":[{"\#(kind)":\#(card)}]}"#), title: nil).videos.first
    }

    // MARK: Обычные карточки сайта

    @Test func classicCard() throws {
        let video = try #require(parsed("gridVideoRenderer", #"""
        {"videoId":"abc","title":{"runs":[{"text":"Первая "},{"text":"часть"}]},
         "shortBylineText":{"runs":[{"text":"Канал","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}]},
         "thumbnailOverlays":[{"thumbnailOverlayTimeStatusRenderer":{"text":{"simpleText":"1:03:33"},"style":"DEFAULT"}}],
         "viewCountText":{"simpleText":"1,604,532 views"},"publishedTimeText":{"simpleText":"2 года назад"}}
        """#))
        #expect((video.id, video.title, video.channelTitle, video.channelId) == ("abc", "Первая часть", "Канал", "UC1"))
        #expect(video.duration == 3_813 && video.viewCount == 1_604_532)
        // Примерный возраст остаётся подписью: точной даты он не даёт.
        #expect(video.publishedTimeText == "2 года назад" && video.publishedAt == nil)
    }

    @Test(arguments: [("1.5K views", 1_500), ("2.3M views", 2_300_000), ("1,234 views", 1_234), ("1,2 тыс. просмотров", 1_200)])
    func views(text: String, number: Int) {
        #expect(parsed("videoRenderer", #"{"videoId":"a","viewCountText":{"simpleText":"\#(text)"}}"#)?.viewCount == number)
        #expect(parsed("videoRenderer", #"{"videoId":"a","shortViewCountText":{"simpleText":"\#(text)"}}"#)?.viewCount == number)
    }

    @Test func ageMayBeInAnotherField() {
        #expect(parsed("videoRenderer", #"{"videoId":"a","dateText":{"simpleText":"5 days ago"}}"#)?.publishedTimeText == "5 days ago")
        #expect(parsed("videoRenderer", #"{"videoId":"a"}"#)?.publishedTimeText == nil)
    }

    /// Метка SHORTS бывает и на длинных роликах, а вертикальная картинка — на любых.
    @Test(arguments: [("0:40", "SHORTS", true), ("3:00", "SHORTS", true), ("3:01", "SHORTS", false), ("0:40", "DEFAULT", false)])
    func shortsMark(length: String, style: String, isShort: Bool) {
        let card = #"""
        {"videoId":"a","lengthText":{"simpleText":"\#(length)"},
         "thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com/a.jpg","width":405,"height":720}]},
         "thumbnailOverlays":[{"thumbnailOverlayTimeStatusRenderer":{"style":"\#(style)"}}]}
        """#
        #expect(parsed("videoRenderer", card)?.isShort == isShort)
    }

    // MARK: Телевизор

    private func tile(_ extra: String = "", action: String = #"{"watchEndpoint":{"videoId":"tv"}}"#, lines: [[String]] = [["Канал"]]) -> String {
        let rows = lines.map { row in
            let items = row.map { #"{"lineItemRenderer":{"text":{"simpleText":"\#($0)"}}}"# }.joined(separator: ",")
            return #"{"lineRenderer":{"items":[\#(items)]}}"#
        }.joined(separator: ",")
        return #"""
        {"contentType":"TILE_CONTENT_TYPE_VIDEO","contentId":"tv","onSelectCommand":\#(action),
         "metadata":{"tileMetadataRenderer":{"title":{"simpleText":"Ролик"},"lines":[\#(rows)]}}\#(extra)}
        """#
    }

    @Test(arguments: [
        #"{"watchEndpoint":{"videoId":"tv"}}"#, #"{"innertubeCommand":{"watchEndpoint":{"videoId":"tv"}}}"#,
        #"{"commandExecutorCommand":{"commands":[]}}"#,
    ])
    func tileActions(action: String) {
        let found = parsed("tileRenderer", tile(action: action))
        #expect(found?.id == "tv" && found?.title == "Ролик" && found?.isShort == false)
    }

    @Test func tileDetails() {
        let menu = #","onLongPressCommand":{"showMenuCommand":{"subtitle":{"simpleText":"Канал • @kanal"}}}"#
        let found = parsed("tileRenderer", tile(menu, lines: [["Канал 24"], ["39K views", "5h ago"]]))
        #expect(found?.channelTitle == "Канал 24" && found?.channelId == "@kanal")
        #expect(found?.viewCount == 39_000 && found?.publishedTimeText == "5h ago")
        let joined = parsed("tileRenderer", tile(lines: [["Канал"], ["5 views • 2 days ago"]]))
        #expect(joined?.viewCount == 5 && joined?.publishedTimeText == "2 days ago")
    }

    /// Метки взяты из ответов YouTube: такие есть только у фильмов из каталога.
    @Test(arguments: [("BADGE_STYLE_TYPE_YPC", true), ("BADGE_STYLE_TYPE_MEDIA", true), ("BADGE_STYLE_TYPE_VERIFIED", false)])
    func tileMovies(style: String, isMovie: Bool) {
        let badge = #"{"lineRenderer":{"items":[{"lineItemRenderer":{"badge":{"metadataBadgeRenderer":{"style":"\#(style)"}}}}]}}"#
        let card = tile(lines: [["Paramount Plus"]]).replacing(#""lines":["#, with: #""lines":[\#(badge),"#)
        #expect(parsed("tileRenderer", card)?.isMovie == isMovie)
        #expect(parsed("tileRenderer", tile())?.isMovie == false)
    }

    @Test func tileShorts() {
        #expect(parsed("tileRenderer", tile(#","style":"TILE_STYLE_YTLR_SHORTS""#))?.isShort == true)
        let nested = #"{"innertubeCommand":{"reelWatchEndpoint":{"videoId":"short"}}}"#
        #expect(parsed("tileRenderer", tile(action: nested)).map { $0.isShort && $0.id == "short" } == true)
    }

    /// Ролики для спонсоров без подписки не запускаются, поэтому в ленте их быть не должно.
    @Test func membersOnlyTilesAreHidden() {
        let overlay = #","header":{"tileHeaderRenderer":{"thumbnailOverlays":[{"thumbnailOverlayMembershipBadgeRenderer":{}}]}}"#
        #expect(parsed("tileRenderer", tile(overlay)) == nil)
        #expect(parsed("tileRenderer", tile(lines: [["Канал"], ["members only"]])) == nil)
        for badge in [#""icon":{"iconType":"MEMBERS_ONLY_BADGE"}"#, #""label":"Member exclusive""#, #""icon":{"iconType":"CHECK"}"#] {
            let card = tile().replacing(#""lines""#, with: #""badges":[{"metadataBadgeRenderer":{\#(badge)}}],"lines""#)
            #expect((parsed("tileRenderer", card) != nil) == badge.contains("CHECK"))
        }
    }

    // MARK: Shorts и новые карточки

    @Test func reel() {
        let found = parsed("reelItemRenderer", #"""
        {"videoId":"r","headline":{"simpleText":"Короткий"},"viewCountText":{"runs":[{"text":"1.5K"},{"text":" views"}]}}
        """#)
        #expect(found?.title == "Короткий" && found?.isShort == true && found?.viewCount == 1_500)
    }

    private func lockup(_ rows: [String], extra: String = "") -> String {
        let parts = rows.map { #"{"metadataParts":[{"text":{"content":"\#($0)"}}]}"# }.joined(separator: ",")
        return #"""
        {"rendererContext":{"commandContext":{"onTap":{"innertubeCommand":{"watchEndpoint":{"videoId":"l"}}}}},
         "metadata":{"lockupMetadataViewModel":{"title":{"content":"Новый"},
         "metadata":{"contentMetadataViewModel":{"metadataRows":[\#(parts)]}}}}\#(extra)}
        """#
    }

    @Test func lockupDetails() {
        let found = parsed("lockupViewModel", lockup(["Канал", "12 тыс. просмотров", "3 дня назад"]))
        #expect(found?.title == "Новый" && found?.channelTitle == "Канал")
        #expect(found?.viewCount == 12_000 && found?.publishedTimeText == "3 дня назад")
        // На странице канала его названия в карточке нет.
        let own = parsed("lockupViewModel", lockup(["12 тыс. просмотров"]))
        #expect(own?.channelTitle == "" && own?.viewCount == 12_000)
        #expect(parsed("lockupViewModel", lockup(["Канал"], extra: #","x":{"publishedDateText":{"content":"вчера"}}"#))?
            .publishedTimeText == "вчера")
    }

    /// В курсах туда же попадает всё описание, и год в нём принимался за число просмотров.
    @Test func longDescriptionIsNotDetails() {
        let text = "Полный курс 2021 года: 40 просмотров хватит, чтобы разобраться во всём с самого начала и до конца"
        #expect(parsed("lockupViewModel", lockup([text]))?.viewCount == nil)
    }
}

@Suite("Страницы лент") struct FeedPageTests {
    @Test func collectsVideosAndNextPage() {
        let page = FeedReader.page(json(#"""
        {"a":[{"richItemRenderer":{"content":{"videoRenderer":{"videoId":"1"}}}},
              {"richItemRenderer":{"content":{"reelItemRenderer":{"videoId":"2"}}}},
              {"adSlotRenderer":{"videoRenderer":{"videoId":"реклама"}}},
              {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"дальше"}}}}]}
        """#), title: "Лента")
        #expect(page.videos.map(\.id) == ["1", "2"] && page.nextPageToken == "дальше" && page.title == "Лента")
        #expect(FeedReader.page(json("{}"), title: nil).videos.isEmpty)
    }

    /// Панель описания канала листается сама по себе, её код — не продолжение ленты.
    @Test func panelsAreNotTheFeed() {
        let page = FeedReader.page(json(#"""
        {"engagementPanels":[{"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"чужой"}}}}]}
        """#), title: nil)
        #expect(page.nextPageToken == nil)
    }

    @Test func playlists() {
        let found = PlaylistReader.playlists(json(#"""
        {"items":[{"gridPlaylistRenderer":{"playlistId":"PL1","title":{"runs":[{"text":"Любимое"}]},
                   "thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com/1.jpg"}]},"videoCountText":{"runs":[{"text":"12"},{"text":" videos"}]}}},
                  {"gridPlaylistRenderer":{"playlistId":"PL2","title":{"simpleText":"Музыка"},"videoCount":"27"}},
                  {"tileRenderer":{"onSelectCommand":{"browseEndpoint":{"browseId":"VLPL3"}},
                   "metadata":{"tileMetadataRenderer":{"title":{"simpleText":"С телевизора"}}}}}]}
        """#))
        #expect(found.map(\.id) == ["PL1", "PL2", "PL3"])
        #expect(found.map(\.title) == ["Любимое", "Музыка", "С телевизора"])
        #expect(found.map(\.videoCount) == [12, 27, nil])
        #expect(found[0].thumbnailURL?.absoluteString == "https://i.ytimg.com/1.jpg")
    }
}
