import Foundation

/// Страница канала и подписка на него.
extension InnerTubeAPI {
    /// Вкладки страницы канала.
    private enum Tab: String {
        case videos = "EgZ2aWRlb3PyBgQKAjoA"
        /// Только шапка, без роликов.
        case about = "EgVhYm91dA=="
    }

    public func channel(_ name: String) async throws -> (channel: Channel, videos: VideoGroup) {
        let id = try await channelID(for: name)
        let page = try await browse(id, after: nil, as: .web)
        let channel = ChannelReader.header(page, id: id)
        return (channel, FeedReader.page(page, title: channel.title))
    }

    /// Просим одно поле: вся страница канала весит около 75 КБ, а оно — 0,2 КБ.
    public func channelAvatar(_ name: String) async throws -> URL? {
        // Телевизионная лента называет канал только именем «@…». Поиск ради картинки не начинаем: он тяжёлый.
        guard let id = name.hasPrefix("@") ? try await resolve(name) : name else { return nil }
        let page = try await browse(id, after: nil, as: .web, params: Tab.about.rawValue, for: .thumbnail,
                                    fields: "metadata/channelMetadataRenderer/avatar")
        return ChannelReader.header(page, id: id).thumbnailURL.map(ChannelReader.small)
    }

    public func channelVideos(_ id: String, after next: String? = nil) async throws -> VideoGroup {
        FeedReader.page(try await browse(id, after: next, as: .web, params: Tab.videos.rawValue), title: nil)
    }

    /// Имя «@…» → идентификатор: сначала спрашиваем сам YouTube, затем ищем.
    private func channelID(for name: String) async throws -> String {
        guard name.hasPrefix("@") else { return name }
        if let id = try? await resolve(name) { return id }
        let onlyChannels = "EgIQAg%3D%3D"
        let results = try await send(Call(endpoint: "search", body: ["query": String(name.dropFirst()), "params": onlyChannels]))
        return ChannelReader.match(handle: name, in: results) ?? name
    }

    private func resolve(_ name: String) async throws -> String? {
        let ask = Call(endpoint: "navigation/resolve_url", body: ["url": "\(Self.site)/\(name)"], fields: "endpoint/browseEndpoint/browseId")
        let id = try await send(ask)["endpoint", "browseEndpoint", "browseId"].string
        return id?.isEmpty == false ? id : nil
    }

    // MARK: Подписка

    public func subscribe(channelId: String) async throws { try await act("subscription/subscribe", ["channelIds": [channelId]]) }

    public func unsubscribe(channelId: String) async throws { try await act("subscription/unsubscribe", ["channelIds": [channelId]]) }
}
