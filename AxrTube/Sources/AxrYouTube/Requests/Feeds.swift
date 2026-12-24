import Foundation

/// Главная, подписки, история, разделы, поиск.
extension InnerTubeAPI {
    /// Страница `id` или её продолжение. Личные страницы открывает телевизионный клиент:
    /// вход по коду с экрана действует только для него.
    func browse(
        _ id: String, after next: String?, as client: ClientProfile = .tv, host: ClientProfile.Host? = nil,
        params: String? = nil, visitor: String? = nil, for purpose: TrafficPurpose = .catalog, fields: String? = nil
    ) async throws -> JSON {
        var body: [String: Any] = next.map { ["continuation": $0] } ?? ["browseId": id]
        if next == nil { body["params"] = params }
        body["visitorData"] = visitor
        let signature: Signature = client.host == .api && host == nil ? .account(authToken) : .none
        return try await send(Call(endpoint: "browse", client: client, signature: signature, purpose: purpose, host: host, body: body, fields: fields))
    }

    /// Без входа отвечает сайт, со входом телевизионный клиент.
    var personalClient: ClientProfile { authToken == nil ? .web : .tv }

    // MARK: Главная

    private func home(after next: String?) async throws -> JSON {
        let response = try await browse("FEwhat_to_watch", after: next, as: personalClient, visitor: visitorData)
        rememberVisitor(response)
        return response
    }

    @discardableResult
    func rememberVisitor(_ response: JSON) -> Bool {
        guard let visitor = response["responseContext", "visitorData"].string, !visitor.isEmpty else { return false }
        visitorData = visitor
        return true
    }

    public func homeShelves(after next: String? = nil) async throws -> [VideoGroup] {
        FeedReader.shelves(try await home(after: next))
    }

    public func followedChannels() async throws -> [Channel] {
        let guide = try await send(Call(endpoint: "guide", client: .tv, signature: .account(authToken)))
        let channels = ChannelReader.guide(guide)
        return channels.isEmpty ? ChannelReader.authors(try await browse("FEsubscriptions", after: nil)) : channels
    }

    // MARK: Ленты

    /// Порядок роликов оставляем как у YouTube: иначе новые страницы вклинивались бы
    /// между уже показанными роликами.
    public func page(of feed: YouTubeFeed, after next: String? = nil) async throws -> VideoGroup {
        switch feed {
        case .subscriptions: FeedReader.page(try await browse("FEsubscriptions", after: next), title: "Subscriptions")
        case .history: FeedReader.page(try await browse("FEhistory", after: next), title: "History")
        case .shorts: try await shorts(after: next)
        case .music: try await topic("FEmusic_home", or: "music", title: "Music", after: next)
        case .gaming: try await topic("FEgaming", or: "gaming", title: "Gaming", after: next)
        case .live: try await topic("FElive_home", or: "live stream", title: "Live", after: next)
        case .sports: try await topic("FEsportsau", or: "sports", title: "Sports", after: next)
        // Своей страницы у новостей нет.
        case .news: try await search("news today", after: next)
        }
    }

    /// Продолжение понимает только тот, кто его выдал, поэтому найденное поиском помечаем.
    private static let foundBySearch = "search:"

    /// Страница раздела, а если YouTube её не отдал — поиск по названию раздела.
    private func topic(_ id: String, or query: String, title: String, after next: String?) async throws -> VideoGroup {
        if let next, !next.hasPrefix(Self.foundBySearch) {
            return FeedReader.page(try await browse(id, after: next, host: .site), title: title)
        }
        if next == nil, let response = try? await browse(id, after: nil, host: .site) {
            let page = FeedReader.page(response, title: title)
            if !page.videos.isEmpty { return page }
        }
        var found = try await search(query, after: next.map { String($0.dropFirst(Self.foundBySearch.count)) })
        found.nextPageToken = found.nextPageToken.map { Self.foundBySearch + $0 }
        return found
    }

    /// Ленту Shorts YouTube закрыл для всех клиентов, остался поиск по метке.
    private func shorts(after next: String?) async throws -> VideoGroup {
        var page = try await search("#shorts", after: next, filter: SearchFilter(duration: .short))
        page.title = "Shorts"
        // Поиск редко помечает Shorts, но фильтр уже отобрал короткие ролики.
        page.videos = page.videos.filter { $0.isShort || ($0.duration ?? .infinity) <= 180 }.map {
            var video = $0
            video.isShort = true
            return video
        }
        return page
    }

    // MARK: Поиск

    /// Язык подписей и порядок выдачи; сами ролики по языку не отбираются.
    private static let searchLanguage = ["hl": "ru", "gl": "RU"]

    public func search(
        _ query: String, after next: String? = nil, filter: SearchFilter = .default
    ) async throws -> VideoGroup {
        var body: [String: Any] = next.map { ["continuation": $0] } ?? ["query": query]
        if next == nil { body["params"] = filter.encodedParams() }
        let context = ClientProfile.web.context(language: Self.searchLanguage)
        return FeedReader.page(try await send(Call(endpoint: "search", context: context, body: body)), title: "Search: \(query)")
    }

    public func searchChannels(query: String, limit: Int = 3) async throws -> [Channel] {
        let results = try await send(Call(endpoint: "search", body: ["query": query]))
        return Array(ChannelReader.found(results).prefix(limit))
    }

    public func suggestions(for text: String) async throws -> [String] {
        // Без `oe` ответ приходит в старой кодировке, и русские подсказки не читаются.
        let parameters = ["client": "youtube", "ds": "yt", "oe": "utf-8", "q": text].merging(Self.searchLanguage) { $1 }
        var link = URLComponents(string: "https://suggestqueries-clients6.youtube.com/complete/search")
        link?.queryItems = parameters.sorted { $0.key < $1.key }.map(URLQueryItem.init)
        guard let url = link?.url, let answer = try await page(url, for: .catalog) else { return [] }
        return SuggestionReader.suggestions(answer)
    }
}
