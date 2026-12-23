import Foundation

public enum LikeStatus: Sendable, Codable {
    case like, dislike, none
}

/// Что показать вместе с роликом: похожие, оценка, главы.
public struct NextInfo: Sendable, Codable {
    public let relatedVideos: [Video]
    public let likeStatus: LikeStatus
    public let chapters: [Chapter]
}

public struct Comment: Sendable, Identifiable {
    public let id: String
    public let author: String
    public let authorAvatarURL: URL?
    public let text: String
    /// Числа и даты уже оформлены YouTube: «1,2 тыс.», «2 дня назад».
    public let likeCount: String
    public let publishedTime: String
    public let isLiked: Bool
}
