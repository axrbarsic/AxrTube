import Foundation

/// Карточка ролика → `Video`. У YouTube несколько поколений карточек, и в одном
/// ответе встречаются разные; каждое описано своей функцией.
enum VideoReader {
    typealias Reader = @Sendable (JSON) -> Video?

    static let readers: [String: Reader] = [
        "videoRenderer": classic, "gridVideoRenderer": classic,
        "compactVideoRenderer": classic, "playlistVideoRenderer": classic,
        "tileRenderer": tile, "reelItemRenderer": reel,
        "lockupViewModel": lockup, "shortsLockupViewModel": shorts,
    ]

    /// Shorts бывают до трёх минут. Метка SHORTS попадается и на длинных роликах,
    /// поэтому сама по себе она ничего не доказывает.
    private static let longestShort: TimeInterval = 180

    // MARK: Сайт, прежние карточки

    @Sendable static func classic(_ card: JSON) -> Video? {
        guard let id = card["videoId"].string else { return nil }
        let owner = card["ownerText"].exists ? card["ownerText"] : card["shortBylineText"]
        let marks = Marks(card["thumbnailOverlays"])
        let duration = card["lengthText"].text.flatMap(Wording.duration) ?? marks.duration
        let badges = card["badges"].list.map { $0["metadataBadgeRenderer"] }
        let views = card["viewCountText"].text ?? card["shortViewCountText"].text
        let menu = menuTokens(card["menu", "menuRenderer", "items"])

        var video = Video(
            id: id, title: card["title"].text ?? card["headline"].text ?? "",
            channelTitle: owner.text ?? "", channelId: owner["runs"].list.first.flatMap(channelID),
            thumbnailURL: card["thumbnail"].picture, duration: duration,
            viewCount: views.flatMap(Wording.number) ?? card["viewCount"].int,
            publishedTimeText: card["publishedTimeText"].text ?? card["dateText"].text ?? Wording.age(in: card),
            isLive: badges.contains { $0["style"].string == "BADGE_STYLE_TYPE_LIVE_NOW" },
            isShort: card["navigationEndpoint", "reelWatchEndpoint"].exists
                || marks.styles.contains("SHORTS") && (duration ?? 0) <= longestShort,
            watchProgress: marks.progress, badges: badges.compactMap { $0["label"].string },
            notInterestedToken: menu["NOT_INTERESTED"], dontLikeToken: menu["DISLIKE"],
            hideChannelToken: menu["BLOCK_CHANNEL"]
        )
        video.channelAvatarURL = avatar(card)
        return video
    }

    /// Коды отзывов из меню карточки: название значка → код.
    static func menuTokens(_ items: JSON) -> [String: String] {
        items.all("menuServiceItemRenderer").reduce(into: [:]) { tokens, item in
            guard let icon = item["icon", "iconType"].string else { return }
            tokens[icon] = item["serviceEndpoint", "feedbackEndpoint", "feedbackToken"].string ?? tokens[icon]
        }
    }

    /// Аватар канала: у каждого поколения карточек он лежит в своём месте.
    static func avatar(_ card: JSON) -> URL? {
        card["channelThumbnailSupportedRenderers", "channelThumbnailWithLinkRenderer", "thumbnail"].picture
            ?? card["channelThumbnail"].picture ?? card.first("avatarViewModel")?["image"].picture
    }

    private static func channelID(_ run: JSON) -> String? {
        run["navigationEndpoint", "browseEndpoint", "browseId"].string
    }

    // MARK: Телевизор

    @Sendable static func tile(_ card: JSON) -> Video? {
        guard ["TILE_CONTENT_TYPE_VIDEO", "TILE_CONTENT_TYPE_REEL"].contains(card["contentType"].string) else { return nil }
        let actions = tileActions(card)
        let watch = actions.map { $0["watchEndpoint"] }.first(where: \.exists)
        let reel = actions.map { $0["reelWatchEndpoint"] }.first(where: \.exists)
        guard let id = reel?["videoId"].string ?? watch?["videoId"].string ?? card["contentId"].string else { return nil }

        let info = card["metadata", "tileMetadataRenderer"], header = card["header", "tileHeaderRenderer"]
        let marks = Marks(header["thumbnailOverlays"]), details = TileDetails(info)
        if marks.isMembersOnly || details.isMembersOnly { return nil }

        var video = Video(
            id: id, title: info["title"].text ?? "", channelTitle: tileOwner(info).text ?? "",
            channelId: tileChannelID(card), thumbnailURL: header["thumbnail"].picture,
            duration: marks.duration, viewCount: details.views, publishedTimeText: details.published,
            isLive: marks.styles.contains("LIVE"), isUpcoming: details.isUpcoming,
            isShort: reel != nil || marks.styles.contains("SHORTS") || card["style"].string == "TILE_STYLE_YTLR_SHORTS",
            watchProgress: marks.progress
        )
        video.isMovie = isMovie(card)
        return video
    }

    /// У фильма из каталога есть ценник («Buy or rent», «Free with ads»), возрастной
    /// рейтинг или своя страница `MV…`. У обычных роликов ничего из этого не бывает.
    private static func isMovie(_ card: JSON) -> Bool {
        card.all("metadataBadgeRenderer").contains {
            ["BADGE_STYLE_TYPE_YPC", "BADGE_STYLE_TYPE_MEDIA"].contains($0["style"].string)
        } || card.all("browseEndpoint").contains { $0["browseId"].string?.hasPrefix("MV") == true }
    }

    /// Действие по нажатию YouTube кладёт в одно из четырёх мест.
    private static func tileActions(_ card: JSON) -> [JSON] {
        [card["onSelectCommand"], card["navigationEndpoint"]].flatMap { [$0, $0["innertubeCommand"]] }
    }

    static func tileOwner(_ info: JSON) -> JSON {
        info["lines"].list.first?["lineRenderer", "items"].list.first?["lineItemRenderer", "text"] ?? JSON(nil)
    }

    /// Если канала нет в самой ссылке, его имя «@…» есть в подписи к меню.
    static func tileChannelID(_ card: JSON) -> String? {
        let actions = tileActions(card)
        return actions.lazy.compactMap { $0["watchEndpoint", "channelId"].string }.first
            ?? actions.lazy.compactMap { $0["browseEndpoint", "browseId"].string }.first
            ?? card["onLongPressCommand", "showMenuCommand", "subtitle"].text?
                .split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("@") }.map(String.init)
    }

    // MARK: Shorts

    @Sendable static func reel(_ card: JSON) -> Video? {
        guard let id = card["videoId"].string else { return nil }
        let owner = card["ownerText"].exists ? card["ownerText"] : card["shortBylineText"]
        // У совместных роликов подписаны оба автора; ролик принадлежит первому.
        let author = owner["runs"].list.first { $0["navigationEndpoint"].exists }
        return Video(
            id: id, title: card["headline"].text ?? "", channelTitle: author?["text"].string ?? owner.text ?? "",
            channelId: card["navigationEndpoint", "reelWatchEndpoint", "channelId"].string ?? author.flatMap(channelID),
            thumbnailURL: card["thumbnail"].picture, viewCount: card["viewCountText"].text.flatMap(Wording.number),
            isShort: true, hasPortraitThumbnail: true
        )
    }

    @Sendable static func shorts(_ card: JSON) -> Video? {
        let reel = card["onTap", "innertubeCommand", "reelWatchEndpoint"]
        guard let id = reel["videoId"].string, !id.isEmpty else { return nil }
        return Video(
            id: id, title: card["overlayMetadata", "primaryText"].text ?? "", channelTitle: "",
            thumbnailURL: reel["thumbnail"].picture ?? card["thumbnailViewModel", "image"].picture,
            viewCount: card["overlayMetadata", "secondaryText"].text.flatMap(Wording.number), isShort: true
        )
    }

    // MARK: Сайт, новые карточки

    @Sendable static func lockup(_ card: JSON) -> Video? {
        let action = card["rendererContext", "commandContext", "onTap", "innertubeCommand"]
        let watch = action["watchEndpoint"], reel = action["reelWatchEndpoint"]
        guard let id = reel["videoId"].string ?? watch["videoId"].string else { return nil }
        let info = card["metadata", "lockupMetadataViewModel"]
        let details = LockupDetails(info["metadata", "contentMetadataViewModel", "metadataRows"])
        let badges = card["contentImage"].all("thumbnailBadgeViewModel")

        var video = Video(
            id: id, title: info["title"].text ?? "", channelTitle: details.channel ?? "",
            channelId: watch["channelId"].string ?? reel["channelId"].string
                ?? info.all("browseEndpoint").lazy.compactMap { $0["browseId"].string }.first { $0.hasPrefix("UC") },
            thumbnailURL: lockupPicture(card["contentImage", "thumbnailViewModel", "image"]),
            duration: badges.lazy.compactMap { $0["text"].string.flatMap(Wording.duration) }.first,
            viewCount: details.views, publishedTimeText: details.published ?? Wording.age(in: info)
                ?? card.first("publishedDateText")?.text,
            isLive: badges.contains { $0["badgeStyle"].string?.contains("LIVE") == true },
            isShort: reel.exists,
            watchProgress: card["contentImage"].first("thumbnailOverlayProgressBarViewModel")?["startPercent"].double.map { $0 / 100 }
        )
        video.channelAvatarURL = avatar(info)
        video.isMovie = card["contentType"].string == "LOCKUP_CONTENT_TYPE_MOVIE"
            || info.all("badgeViewModel").contains { ["BADGE_COMMERCE", "BADGE_MEDIA"].contains($0["badgeStyle"].string) }
        return video
    }

    /// Мелкую картинку не берём: у приложения есть адрес крупнее.
    private static func lockupPicture(_ image: JSON) -> URL? {
        let width = (image["sources"].list.last ?? image["thumbnails"].list.last)?["width"].int
        return (width ?? 0) < 400 && image["sources"].exists ? nil : image.picture
    }
}
