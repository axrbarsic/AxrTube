import Foundation

/// Страница просмотра: что смотреть дальше, оценка, главы, комментарии.
enum WatchPageReader {
    /// «Далее»: сколько роликов показываем под плеером.
    private static let relatedLimit = 25

    static func related(_ page: JSON) -> [Video] {
        let column = page["contents", "twoColumnWatchNextResults", "secondaryResults"]
        return Array(FeedReader.page(column.exists ? column : page["contents"], title: nil).videos.prefix(relatedLimit))
    }

    static func like(_ page: JSON) -> LikeStatus {
        var status: LikeStatus?
        page.walk { name, value in
            if status != nil { return true }
            if name == "likeStatus", let mark = value.string {
                status = ["LIKE": .like, "DISLIKE": .dislike][mark] ?? LikeStatus.none
            } else if name == "segmentedLikeDislikeButtonRenderer" {
                let isOn = { value[$0, "toggleButtonRenderer", "isToggled"].bool == true }
                status = isOn("likeButton") ? .like : isOn("dislikeButton") ? .dislike : LikeStatus.none
            }
            return status != nil
        }
        return status ?? .none
    }

    static func chapters(_ page: JSON) -> [Chapter] {
        page.all("macroMarkersListItemRenderer").compactMap { mark in
            let start = mark["onTap", "watchEndpoint", "startTimeSeconds"].double
                ?? mark["timeDescription"].text.flatMap(Wording.duration)
            return start.map { Chapter(title: mark["title"].text ?? "", startTime: $0) }
        }.sorted { $0.startTime < $1.startTime }
    }

    static func feedbackToken(_ icon: String, in page: JSON) -> String? { VideoReader.menuTokens(page)[icon] }

    /// Код, по которому загружаются комментарии. Панелей на странице несколько.
    static func commentsToken(_ page: JSON) -> String? {
        page["engagementPanels"].list.lazy.map { $0["engagementPanelSectionListRenderer"] }.filter { panel in
            let title = panel["header", "engagementPanelTitleHeaderRenderer", "title"].text ?? ""
            return ((panel["panelIdentifier"].string ?? "") + title).lowercased().contains("comment")
        }.compactMap { panel in
            panel["content"].all("continuationItemRenderer").lazy
                .compactMap { $0["continuationEndpoint", "continuationCommand", "token"].string }.first
        }.first
    }

    static func comments(_ response: JSON) -> [Comment] {
        let modern = response["frameworkUpdates", "entityBatchUpdate", "mutations"].list
            .map { $0["payload", "commentEntityPayload"] }.filter(\.exists).map { entry in
                let text = entry["properties"], state = text["toolbarState"]
                return Comment(
                    id: text["commentId"].string ?? UUID().uuidString, author: entry["author", "displayName"].string ?? "",
                    authorAvatarURL: entry["author", "avatarThumbnailUrl"].url, text: text["content"].text ?? "",
                    likeCount: state["likeCountNotliked"].string ?? "", publishedTime: text["publishedTime"].string ?? "",
                    isLiked: state["likeState"].string == "LIKE_STATE_LIKED"
                )
            }
        if !modern.isEmpty { return modern }
        return response.all("commentRenderer").map { entry in
            Comment(
                id: entry["commentId"].string ?? UUID().uuidString, author: entry["authorText"].text ?? "",
                authorAvatarURL: entry["authorThumbnail"].picture, text: entry["contentText"].text ?? "",
                likeCount: entry["voteCount"].text ?? "", publishedTime: entry["publishedTimeText"].text ?? "",
                isLiked: entry["isLiked"].bool == true
            )
        }
    }
}
