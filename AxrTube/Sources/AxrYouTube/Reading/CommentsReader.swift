import Foundation

/// Порядок комментариев, который предлагает YouTube: «Популярные», «Новые».
public struct CommentSortOption: Sendable, Hashable, Identifiable {
    public let title: String
    public let token: String
    public var id: String { token }
}

/// Страница комментариев или ответов в том порядке, в каком их показывает YouTube.
public struct CommentsPage: Sendable {
    public var comments: [Comment]
    public var nextToken: String?
    public var sortOptions: [CommentSortOption]
    /// Идентификатор комментария → код загрузки ответов на него.
    public var replyTokens: [String: String]
    /// Идентификатор комментария → подпись «12 ответов».
    public var replyLabels: [String: String]

    public static let empty = CommentsPage(comments: [], nextToken: nil, sortOptions: [], replyTokens: [:], replyLabels: [:])
}

enum CommentsReader {
    static func page(_ response: JSON) -> CommentsPage {
        var page = CommentsPage.empty, order: [String] = []
        response["onResponseReceivedEndpoints"].walk { name, value in
            switch name {
            case "sortFilterSubMenuRenderer":
                if page.sortOptions.isEmpty { page.sortOptions = value["subMenuItems"].list.compactMap(sortOption) }
            case "commentThreadRenderer":
                let thread = value["commentViewModel", "commentViewModel"], old = value["comment", "commentRenderer"]
                guard let id = thread["commentId"].string ?? old["commentId"].string else { return true }
                order.append(id)
                let replies = value["replies", "commentRepliesRenderer"]
                page.replyTokens[id] = replies["contents"].list.lazy.map { $0["continuationItemRenderer"] }
                    .first(where: \.exists).flatMap(token)
                page.replyLabels[id] = replies["viewReplies", "buttonRenderer", "text"].text
                return true
            case "commentViewModel":
                if let id = value["commentId"].string { order.append(id) }
            case "continuationItemRenderer":
                page.nextToken = token(value) ?? page.nextToken
            default: break
            }
            return false
        }

        // Сами тексты приходят отдельным списком, и его порядок ничего не значит.
        let place = Dictionary(order.enumerated().map { ($1, $0) }) { first, _ in first }
        var seen: Set<String> = []
        page.comments = WatchPageReader.comments(response).filter { seen.insert($0.id).inserted }.enumerated()
            .sorted { (place[$0.element.id] ?? .max, $0.offset) < (place[$1.element.id] ?? .max, $1.offset) }.map(\.element)
        return page
    }

    private static func token(_ item: JSON) -> String? {
        let command = item["continuationEndpoint"].exists ? item["continuationEndpoint"] : item["button", "buttonRenderer", "command"]
        return command["continuationCommand", "token"].string
    }

    private static func sortOption(_ item: JSON) -> CommentSortOption? {
        guard let title = item["title"].string,
              let token = item["serviceEndpoint", "continuationCommand", "token"].string else { return nil }
        return CommentSortOption(title: title, token: token)
    }
}
