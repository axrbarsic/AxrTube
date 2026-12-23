import Foundation

/// Оценки и отзывы о рекомендациях.
extension InnerTubeAPI {
    /// Действие от имени вошедшего пользователя.
    func act(_ endpoint: String, _ body: [String: Any]) async throws {
        try await send(Call(endpoint: endpoint, client: .tv, signature: .account(authToken), purpose: .action, body: body))
    }

    public func like(videoId: String) async throws { try await rate("like", videoId) }
    public func dislike(videoId: String) async throws { try await rate("dislike", videoId) }
    /// Снимает любую из двух оценок.
    public func removeLike(videoId: String) async throws { try await rate("removelike", videoId) }

    private func rate(_ mark: String, _ videoId: String) async throws {
        try await act("like/" + mark, ["target": ["videoId": videoId]])
    }

    /// «Не интересует», «Не рекомендовать канал» и подобное отличаются только кодом.
    public func sendFeedback(token: String) async throws { try await act("feedback", ["feedbackTokens": [token]]) }

    /// Телевизионная лента не присылает этих кодов, поэтому берём их со страницы ролика.
    /// Значок меню: `NOT_INTERESTED`, `DISLIKE` или `BLOCK_CHANNEL`.
    public func sendFeedbackForVideo(videoId: String, iconType: String) async throws {
        let page = try await watchPage(videoId, for: .action)
        if let token = WatchPageReader.feedbackToken(iconType, in: page) { try await sendFeedback(token: token) }
    }
}
