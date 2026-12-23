import Foundation

/// Строка канала под плеером и число отметок «нравится».
public struct WatchOwnerInfo: Sendable, Equatable {
    public var channelId: String?
    public var channelTitle: String?
    public var avatarURL: URL?
    public var subscriberText: String?
    public var likeCountText: String?

    public init(
        channelId: String? = nil, channelTitle: String? = nil, avatarURL: URL? = nil,
        subscriberText: String? = nil, likeCountText: String? = nil
    ) {
        self.channelId = channelId
        self.channelTitle = channelTitle
        self.avatarURL = avatarURL
        self.subscriberText = subscriberText
        self.likeCountText = likeCountText
    }
}

extension WatchPageReader {
    static func owner(_ page: JSON) -> WatchOwnerInfo {
        let owner = page.first("videoOwnerRenderer") ?? JSON(nil), like = page.first("likeButtonViewModel")
        return WatchOwnerInfo(
            channelId: owner["navigationEndpoint", "browseEndpoint", "browseId"].string, channelTitle: owner["title"].text,
            avatarURL: owner["thumbnail"].picture, subscriberText: owner["subscriberCountText"].text,
            likeCountText: like.flatMap { ($0.first("defaultButtonViewModel") ?? $0).buttonTitle }
        )
    }

    static func subscription(_ page: JSON) -> (channelID: String, isSubscribed: Bool)? {
        page.all("subscribeButtonRenderer").lazy.compactMap { button in
            guard let channel = button["channelId"].string, let isOn = button["subscribed"].bool else { return nil }
            return (channel, isOn)
        }.first
    }
}

private extension JSON {
    var buttonTitle: String? {
        all("buttonViewModel").lazy.compactMap { $0["title"].string }.first { !$0.isEmpty }
    }
}
