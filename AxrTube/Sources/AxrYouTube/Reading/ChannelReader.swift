import Foundation

/// Каналы из бокового меню, ленты подписок и страницы канала.
enum ChannelReader {
    /// Боковое меню телевизора: подписки вместе с аватарами.
    static func guide(_ response: JSON) -> [Channel] {
        SubscribedChannelCatalogPolicy.sortedDeduplicated(response.all("guideEntryRenderer").compactMap { entry in
            // Кроме каналов, в меню лежат «Главная», «В тренде» и подобное.
            guard let id = entry["navigationEndpoint", "browseEndpoint", "browseId"].string,
                  id.hasPrefix("UC") || id.hasPrefix("@") else { return nil }
            return Channel(
                id: id, title: entry["formattedTitle"].text ?? entry["title"].string ?? "",
                thumbnailURL: entry["thumbnail"].picture ?? entry["thumbnailDetails"].picture ?? entry["icon"].picture
            )
        })
    }

    /// Запасной путь: авторы роликов из ленты подписок, без аватаров.
    static func authors(_ response: JSON) -> [Channel] {
        SubscribedChannelCatalogPolicy.sortedDeduplicated(response.all("tileRenderer").compactMap { tile in
            guard tile["contentType"].string == "TILE_CONTENT_TYPE_VIDEO",
                  let id = VideoReader.tileChannelID(tile), !id.isEmpty else { return nil }
            let owner = VideoReader.tileOwner(tile["metadata", "tileMetadataRenderer"])
            // У совместного ролика берём только того автора, на которого подписаны.
            let name = owner["runs"].list.first { $0["navigationEndpoint", "browseEndpoint", "browseId"].string == id }
            return Channel(id: id, title: name?["text"].string ?? owner.text ?? "")
        })
    }

    /// Аватар 900×900 весит десятки килобайт, а кружок на экране не больше 60 точек.
    static func small(_ picture: URL) -> URL {
        let address = picture.absoluteString
        guard let size = address.range(of: "=s[0-9]+", options: .regularExpression) else { return picture }
        return URL(string: address.replacingCharacters(in: size, with: "=s176").replacingOccurrences(of: "-no-rj", with: "-rj")) ?? picture
    }

    /// Шапка страницы канала. `id` нужен, если сама страница его не назвала.
    static func header(_ page: JSON, id: String) -> Channel {
        let old = page["header", "c4TabbedHeaderRenderer"], new = page["header", "pageHeaderRenderer"]
        let model = new["content", "pageHeaderViewModel"], about = page["metadata", "channelMetadataRenderer"]
        let ownID = about["externalId"].string
        return Channel(
            id: ownID?.hasPrefix("UC") == true ? ownID ?? id : id,
            title: old["title"].string ?? new["pageTitle"].string ?? model["title"].text ?? "",
            description: old["description"].text,
            thumbnailURL: old["avatar"].picture ?? model["image"].first("avatarViewModel")?["image"].picture
                ?? about["avatar"].picture,
            subscriberCount: old["subscriberCountText"].text
        )
    }

    /// Каналы, которые YouTube поставил в смешанную выдачу поиска.
    static func found(_ results: JSON) -> [Channel] {
        var seen: Set<String> = []
        return results["contents"].all("channelRenderer").compactMap { card in
            guard let id = card["channelId"].string, !id.isEmpty, seen.insert(id).inserted else { return nil }
            // В первом поле теперь имя «@…», а число подписчиков во втором.
            let about = [card["subscriberCountText"].text, card["videoCountText"].text]
                .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " • ")
            return Channel(id: id, title: card["title"].text ?? "", thumbnailURL: card["thumbnail"].picture,
                           subscriberCount: about.isEmpty ? nil : about)
        }
    }

    /// Канал из результатов поиска, чей адрес точно совпал с именем «@…».
    static func match(handle: String, in results: JSON) -> String? {
        results.all("channelRenderer").first { channel in
            let link = channel["longBylineText", "runs"].list.first?["navigationEndpoint", "browseEndpoint", "canonicalBaseUrl"]
            return link?.string?.lowercased() == "/" + handle.lowercased()
        }?["channelId"].string
    }
}
