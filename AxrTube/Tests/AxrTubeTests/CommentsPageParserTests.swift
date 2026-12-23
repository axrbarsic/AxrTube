import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Comments paging parser")
struct CommentsPageParserTests {
    /// Тексты комментариев приходят отдельно от их порядка.
    private func page(_ json: [String: Any], comments: [String]) -> CommentsPage {
        var json = json
        json["frameworkUpdates"] = ["entityBatchUpdate": ["mutations": comments.map {
            ["payload": ["commentEntityPayload": ["properties": ["commentId": $0]]]]
        }]]
        return CommentsReader.page(JSON(json))
    }

    private func thread(_ id: String, replyToken: String? = nil) -> [String: Any] {
        var thread: [String: Any] = ["commentViewModel": ["commentViewModel": ["commentId": id]]]
        if let replyToken {
            thread["replies"] = ["commentRepliesRenderer": [
                "contents": [["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": replyToken]]]]],
                "viewReplies": ["buttonRenderer": ["text": ["simpleText": "3 ответа"]]],
            ]]
        }
        return ["commentThreadRenderer": thread]
    }

    @Test func ordersByThreadsAndReadsCursors() {
        let json: [String: Any] = ["onResponseReceivedEndpoints": [[
            "reloadContinuationItemsCommand": ["continuationItems": [
                ["commentsHeaderRenderer": ["sortMenu": ["sortFilterSubMenuRenderer": ["subMenuItems": [
                    ["title": "Популярные", "serviceEndpoint": ["continuationCommand": ["token": "top"]]],
                    ["title": "Новые", "serviceEndpoint": ["continuationCommand": ["token": "new"]]],
                ]]]]],
                thread("b", replyToken: "rb"),
                thread("a"),
                ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "page2"]]]],
            ]],
        ]]]
        let page = page(json, comments: ["a", "b"])
        #expect(page.comments.map(\.id) == ["b", "a"])
        #expect(page.nextToken == "page2")
        #expect(page.sortOptions.map(\.title) == ["Популярные", "Новые"])
        #expect(page.replyTokens == ["b": "rb"])
        #expect(page.replyLabels["b"] == "3 ответа")
    }

    @Test func replyCursorIsNotThePageCursor() {
        let json: [String: Any] = ["onResponseReceivedEndpoints": [[
            "appendContinuationItemsAction": ["continuationItems": [thread("x", replyToken: "rx")]],
        ]]]
        let page = page(json, comments: ["x"])
        #expect(page.nextToken == nil)
        #expect(page.replyTokens["x"] == "rx")
    }

    @Test func replyPageUsesShowMoreButton() {
        let json: [String: Any] = ["onResponseReceivedEndpoints": [[
            "appendContinuationItemsAction": ["continuationItems": [
                ["commentViewModel": ["commentId": "r1"]],
                ["continuationItemRenderer": ["button": ["buttonRenderer": ["command": ["continuationCommand": ["token": "more"]]]]]],
            ]],
        ]]]
        let page = page(json, comments: ["r1"])
        #expect(page.comments.map(\.id) == ["r1"])
        #expect(page.nextToken == "more")
    }
}

@Suite("Watch owner parser")
struct WatchOwnerParserTests {
    @Test func readsOwnerLikesAndSubscription() {
        let json: [String: Any] = ["contents": ["twoColumnWatchNextResults": ["results": ["results": ["contents": [
            ["videoPrimaryInfoRenderer": ["videoActions": ["menuRenderer": ["topLevelButtons": [[
                "segmentedLikeDislikeButtonViewModel": ["likeButtonViewModel": ["likeButtonViewModel": [
                    "toggleButtonViewModel": ["toggleButtonViewModel": [
                        "defaultButtonViewModel": ["buttonViewModel": ["title": "12 тыс."]],
                        "toggledButtonViewModel": ["buttonViewModel": ["title": "12 тыс. +1"]],
                    ]],
                ]]],
            ]]]]]],
            ["videoSecondaryInfoRenderer": [
                "owner": ["videoOwnerRenderer": [
                    "title": ["simpleText": "Канал"],
                    "subscriberCountText": ["simpleText": "1,2 млн подписчиков"],
                    "thumbnail": ["thumbnails": [["url": "//yt3.ggpht.com/a"], ["url": "//yt3.ggpht.com/b"]]],
                    "navigationEndpoint": ["browseEndpoint": ["browseId": "UC1"]],
                ]],
                "subscribeButton": ["subscribeButtonRenderer": ["subscribed": true]],
            ]],
        ]]]]]]
        let info = WatchPageReader.owner(JSON(json))
        #expect(info.channelTitle == "Канал")
        #expect(info.subscriberText == "1,2 млн подписчиков")
        #expect(info.avatarURL?.absoluteString == "https://yt3.ggpht.com/b")
        #expect(info.channelId == "UC1")
        #expect(info.likeCountText == "12 тыс.")
        #expect(info.isSubscribed == true)
    }
}
