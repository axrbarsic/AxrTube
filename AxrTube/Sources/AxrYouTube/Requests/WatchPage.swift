import Foundation

/// Всё, что показано под плеером.
extension InnerTubeAPI {
    func watchPage(
        _ videoId: String, as client: ClientProfile = .web, signature: Signature = .none, for purpose: TrafficPurpose
    ) async throws -> JSON {
        try await send(Call(endpoint: "next", client: client, signature: signature, purpose: purpose, body: ["videoId": videoId]))
    }

    /// Ролики и главы есть только в ответе сайта, а оценка — только у телевизора.
    public func fetchNextInfo(videoId: String) async throws -> NextInfo {
        var like = LikeStatus.none
        if let authToken {
            like = WatchPageReader.like(
                try await watchPage(videoId, as: .tv, signature: .account(authToken), for: .recommendations)
            )
        }
        let page = try await watchPage(videoId, for: .recommendations)
        return NextInfo(relatedVideos: WatchPageReader.related(page), likeStatus: like, chapters: WatchPageReader.chapters(page))
    }

    /// Счётчики и аватар. О подписке сайт не знает: вход действует только для телевизора.
    public func fetchWatchOwner(videoId: String) async throws -> WatchOwnerInfo {
        return WatchPageReader.owner(try await watchPage(videoId, for: .catalog))
    }

    /// Подписан ли аккаунт на автора ролика. Полный ответ весит 160 КБ, эти поля меньше одного.
    public func subscription(ofVideo videoId: String) async throws -> (channelID: String, isSubscribed: Bool) {
        guard let authToken else { throw APIError.notAuthenticated }
        let button = "subscribeButtonRenderer(subscribed,channelId)"
        let page = try await send(Call(
            endpoint: "next", client: .tv, signature: .account(authToken), purpose: .catalog, body: ["videoId": videoId],
            fields: "transportControls.transportControlsRenderer.buttons.button.\(button),"
                + "contents.singleColumnWatchNextResults.results.results.contents.itemSectionRenderer.contents"
                + ".videoMetadataRenderer.owner.videoOwnerRenderer.subscribeButton.\(button)"
        ))
        guard let found = WatchPageReader.subscription(page) else { throw APIError.decodingError("subscribeButtonRenderer") }
        return found
    }

    // MARK: Комментарии

    public func fetchComments(videoId: String) async throws -> [Comment] { try await fetchCommentsPage(videoId: videoId).comments }

    public func fetchCommentsPage(videoId: String) async throws -> CommentsPage {
        guard let token = WatchPageReader.commentsToken(try await watchPage(videoId, for: .comments)) else { return .empty }
        return try await fetchCommentsPage(continuation: token)
    }

    /// Следующая страница, другой порядок или ответы на комментарий.
    public func fetchCommentsPage(continuation: String) async throws -> CommentsPage {
        CommentsReader.page(try await send(Call(endpoint: "next", purpose: .comments, body: ["continuation": continuation])))
    }
}
