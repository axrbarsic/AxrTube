import Foundation

/// Строка канала под плеером и число отметок «нравится».
public struct WatchOwnerInfo: Sendable, Equatable {
    public var channelId: String?
    public var channelTitle: String?
    public var avatarURL: URL?
    public var subscriberText: String?
    public var likeCountText: String?
    /// `nil`, если по ответу нельзя понять, подписан ли аккаунт.
    public var isSubscribed: Bool?

    public init(
        channelId: String? = nil, channelTitle: String? = nil, avatarURL: URL? = nil,
        subscriberText: String? = nil, likeCountText: String? = nil, isSubscribed: Bool? = nil
    ) {
        self.channelId = channelId
        self.channelTitle = channelTitle
        self.avatarURL = avatarURL
        self.subscriberText = subscriberText
        self.likeCountText = likeCountText
        self.isSubscribed = isSubscribed
    }
}

extension WatchPageReader {
    static func owner(_ page: JSON) -> WatchOwnerInfo {
        let owner = page.first("videoOwnerRenderer") ?? JSON(nil), like = page.first("likeButtonViewModel")
        return WatchOwnerInfo(
            channelId: owner["navigationEndpoint", "browseEndpoint", "browseId"].string, channelTitle: owner["title"].text,
            avatarURL: owner["thumbnail"].picture, subscriberText: owner["subscriberCountText"].text,
            likeCountText: like.flatMap { ($0.first("defaultButtonViewModel") ?? $0).buttonTitle },
            isSubscribed: page.first("subscribeButtonRenderer")?["subscribed"].bool
                ?? page.first("subscriptionStateEntity")?["subscribed"].bool
        )
    }
}

private extension JSON {
    var buttonTitle: String? {
        all("buttonViewModel").lazy.compactMap { $0["title"].string }.first { !$0.isEmpty }
    }
}
