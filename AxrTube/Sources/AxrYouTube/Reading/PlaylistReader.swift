import Foundation

/// Плейлисты из библиотеки пользователя.
enum PlaylistReader {
    static func playlists(_ response: JSON) -> [PlaylistInfo] {
        var found: [PlaylistInfo] = []
        response.walk { name, value in
            let playlist: PlaylistInfo? = switch name {
            case "playlistRenderer", "gridPlaylistRenderer", "compactPlaylistRenderer": card(value)
            case "tileRenderer": tile(value)
            case "specialCollectionRenderer": special(value)
            default: nil
            }
            if let playlist { found.append(playlist) }
            return playlist != nil
        }
        tubeLog.notice("Библиотека: \(found.count, privacy: .public) playlists")
        return found
    }

    private static func card(_ card: JSON) -> PlaylistInfo? {
        guard let id = card["playlistId"].string, let title = card["title"].text ?? card["title"].string else { return nil }
        return PlaylistInfo(id: id, title: title, videoCount: count(card),
                            thumbnailURL: card["thumbnails"].list.first?.picture ?? card["thumbnail"].picture)
    }

    /// Плитка плейлиста ведёт на страницу «VL» + его идентификатор.
    private static func tile(_ card: JSON) -> PlaylistInfo? {
        let title = card["metadata", "tileMetadataRenderer", "title"]
        guard let page = card["onSelectCommand"].first("browseEndpoint")?["browseId"].string, page.hasPrefix("VL"),
              let name = title.text ?? title.string else { return nil }
        return PlaylistInfo(id: String(page.dropFirst(2)), title: name,
                            thumbnailURL: card["header", "tileHeaderRenderer", "thumbnail"].picture
                                ?? card["thumbnail"].picture ?? card["thumbnails"].list.first?.picture)
    }

    /// Встроенные списки: «Смотреть позже» и «Понравившиеся».
    private static func special(_ card: JSON) -> PlaylistInfo? {
        guard let id = card["collectionId"].string else { return nil }
        let picture = card["thumbnail"].picture
            ?? card["thumbnail", "collectionThumbnailRenderer", "details"].list.first?.picture
            ?? card["thumbnailRenderer"].picture
            ?? card["header", "specialCollectionHeaderRenderer", "thumbnail"].picture
        return PlaylistInfo(id: id, title: card["title"].text ?? id, videoCount: count(card), thumbnailURL: picture)
    }

    private static func count(_ card: JSON) -> Int? {
        card["videoCount"].int ?? ["videoCountText", "totalCountText", "videoCountShortText"].lazy
            .compactMap { card[$0].text.flatMap(Wording.number) }.first
    }
}
