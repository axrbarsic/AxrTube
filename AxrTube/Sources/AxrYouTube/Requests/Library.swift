import Foundation

/// Плейлисты и «Смотреть позже».
extension InnerTubeAPI {
    private static let watchLater = "WL"

    public func playlists() async throws -> [PlaylistInfo] {
        let found = PlaylistReader.playlists(try await browse("FElibrary", after: nil))
        // «Смотреть позже» есть у каждого, но в ответе встречается не всегда.
        let hasWatchLater = found.contains { $0.id == Self.watchLater }
        return (hasWatchLater ? [] : [PlaylistInfo(id: Self.watchLater, title: "Watch Later")]) + found
    }

    public func playlistVideos(_ id: String, after next: String? = nil) async throws -> VideoGroup {
        FeedReader.page(try await browse("VL" + id, after: next, as: personalClient), title: nil)
    }

    // MARK: Смотреть позже

    private static func adding(_ id: String) -> [String: String] { ["action": "ACTION_ADD_VIDEO", "addedVideoId": id] }
    private static func removing(_ id: String) -> [String: String] { ["action": "ACTION_REMOVE_VIDEO", "removedVideoId": id] }

    private func editWatchLater(_ change: [String: String], token: String?) async throws -> JSON {
        try await send(Call(
            endpoint: "browse/edit_playlist", client: .tv, signature: .account(token), purpose: .action,
            body: ["playlistId": Self.watchLater, "actions": [change]]
        ))
    }

    public func addToWatchLater(videoId: String) async throws {
        _ = try await editWatchLater(Self.adding(videoId), token: authToken)
    }

    public func removeFromWatchLater(videoId: String) async throws {
        _ = try await editWatchLater(Self.removing(videoId), token: authToken)
    }

    public func addToWatchLater(videoId: String, expectedAuthGeneration: UInt64) async throws {
        try await confirmedEdit(Self.adding(videoId), generation: expectedAuthGeneration)
    }

    public func removeFromWatchLater(videoId: String, expectedAuthGeneration: UInt64) async throws {
        try await confirmedEdit(Self.removing(videoId), generation: expectedAuthGeneration)
    }

    /// Правка считается сделанной, только если YouTube её подтвердил и аккаунт за это
    /// время не сменился.
    private func confirmedEdit(_ change: [String: String], generation: UInt64) async throws {
        let answer = try await editWatchLater(change, token: bearer(generation: generation))
        _ = try bearer(generation: generation)
        guard Self.isConfirmed(answer) else {
            throw APIError.unavailable("YouTube did not confirm the Watch Later change.")
        }
    }

    static func isConfirmed(_ answer: JSON) -> Bool {
        if answer["error"].exists { return false }
        guard let status = answer["status"].string else { return !answer["playlistEditResults"].list.isEmpty }
        return ["STATUS_SUCCEEDED", "STATUS_SUCCESS", "SUCCEEDED", "OK"].contains(status)
    }

    public func fetchWatchLaterPage(
        continuationToken: String? = nil, expectedAuthGeneration generation: UInt64
    ) async throws -> VideoGroup {
        let token = try bearer(generation: generation)
        let body = continuationToken.map { ["continuation": $0] } ?? ["browseId": "VL" + Self.watchLater]
        let answer = try await send(Call(endpoint: "browse", client: .tv, signature: .account(token), body: body))
        _ = try bearer(generation: generation)
        if answer["error"].exists { throw APIError.unavailable("Watch Later could not be loaded.") }
        return FeedReader.page(answer, title: nil)
    }

    /// Проверка после неясного ответа: успел ли ролик попасть в список.
    public func watchLaterContains(videoId: String, expectedAuthGeneration: UInt64) async throws -> Bool {
        var next: String?, visited: Set<String> = []
        while true {
            let page = try await fetchWatchLaterPage(continuationToken: next, expectedAuthGeneration: expectedAuthGeneration)
            if page.videos.contains(where: { $0.id == videoId }) { return true }
            guard let token = page.nextPageToken, !token.isEmpty else { return false }
            guard visited.insert(token).inserted, visited.count <= 250 else {
                throw APIError.unavailable("Watch Later reconciliation could not finish.")
            }
            next = token
        }
    }
}
