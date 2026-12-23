import Foundation

/// Адреса потоков и сведения о ролике.
extension InnerTubeAPI {
    /// - Parameter signedIn: отвечать для аккаунта, если вход выполнен.
    package func fetchPlayerInfo(
        videoId: String, as client: ClientProfile = .iOS, signedIn: Bool = false, fields: String? = nil
    ) async throws -> PlayerInfo {
        var signature = Signature.none
        if signedIn { signature = client.host == .api ? .account(authToken) : .site }
        return try PlayerReader.info(try await askPlayer(videoId, as: client, signature: signature, fields: fields), videoId: videoId)
    }

    /// Плеер сайта, строго по ключу входа.
    package func fetchWebAccountPlayerInfo(videoId: String) async throws -> PlayerInfo {
        guard let authToken else { throw APIError.notAuthenticated }
        return try PlayerReader.info(
            try await askPlayer(videoId, as: .webAccount, signature: .siteToken(authToken)), videoId: videoId
        )
    }

    public func fetchEndCards(videoId: String) async throws -> [EndCard] {
        PlayerReader.endCards(try await askPlayer(videoId, as: .web, for: .recommendations))
    }

    /// День выхода ролика. Клиенты заполняют это поле не всегда, поэтому источников три,
    /// последний — страница просмотра. Ошибка — только если не ответил ни один.
    public func publicationDate(of videoId: String) async throws -> Date? {
        var failure: Error?, answered = false
        for client in [ClientProfile.iOS, .web] {
            do {
                let response = try await askPlayer(videoId, as: client, for: .enrichment)
                if let date = PlayerReader.publicationDate(response) { return date }
                answered = true
            } catch { failure = error }
        }
        do {
            let html = try await page(Self.watchURL(videoId), for: .enrichment, agent: ClientProfile.web.userAgent)
            return html.flatMap(YouTubePublicationDateParser.parseWatchHTML)
        } catch { failure = error }
        if let failure, !answered { throw failure }
        return nil
    }

    private static func watchURL(_ videoId: String) -> URL {
        URL(string: site + "/watch")!.appending(queryItems: [URLQueryItem(name: "v", value: videoId)])
    }

    // MARK: Запрос

    func askPlayer(
        _ videoId: String, as client: ClientProfile, signature: Signature = .none, for purpose: TrafficPurpose = .streamAddress,
        fields: String? = nil
    ) async throws -> JSON {
        let needs = client.needs
        var body: [String: Any] = ["videoId": videoId], playback: [String: Any] = [:]
        if needs.contains(.ageConsent) { (body["racyCheckOk"], body["contentCheckOk"]) = (true, true) }
        if needs.contains(.html5) { playback["html5Preference"] = "HTML5_PREF_WANTS" }
        // За версией плеера пришлось бы скачать всю главную страницу, а лёгкому ответу она не нужна.
        if needs.contains(.timestamp), fields == nil { playback["signatureTimestamp"] = await signatureTimestamp() }
        if needs.contains(.embedPage) {
            body["thirdParty"] = ["embedUrl": "\(Self.site)/embed/\(videoId)"]
            playback["referer"] = Self.watchURL(videoId).absoluteString
        }
        if !playback.isEmpty { body["playbackContext"] = ["contentPlaybackContext": playback] }
        if needs.contains(.attestation), let token = await attestation(for: videoId) {
            body["serviceIntegrityDimensions"] = ["poToken": token]
        }

        var call = Call(endpoint: "player", client: client, signature: signature, purpose: purpose, body: body)
        let isStranger = visitorData == nil
        call.context = client.context(visitor: needs.contains(.visitor) ? visitorData : nil)
        // Первый ответ незнакомцу нужен только ради номера посетителя.
        let introduces = needs.contains(.secondTry) && isStranger
        call.fields = introduces && fields != nil ? "responseContext.visitorData" : fields
        var response = try await send(call)
        guard introduces, rememberVisitor(response) else {
            guard call.fields != fields else { return response }
            call.fields = fields
            response = try await send(call)
            return response
        }
        call.fields = fields
        call.context = client.context(visitor: visitorData)
        return try await send(call)
    }

    /// Версия плеера сайта. Без неё часть клиентов отвечает «обновите страницу».
    private func signatureTimestamp() async -> Int? {
        if let known = playerTimestamp, -known.date.timeIntervalSinceNow < 3600 { return known.value }
        guard let html = try? await page(URL(string: Self.site + "/")!, for: .streamAddress),
              let value = html.firstMatch(of: /"STS"\s*:\s*(\d+)/).flatMap({ Int($0.1) }) else { return nil }
        playerTimestamp = (value, .now)
        return value
    }

    /// Подтверждение телевизионного входа. Не получили — запрос идёт без него.
    private func attestation(for videoId: String) async -> String? {
        guard let authToken else { return nil }
        let answer = try? await send(Call(
            endpoint: "att/get", client: .tv, signature: .account(authToken), purpose: .streamAddress,
            context: ClientProfile.tv.context(visitor: visitorData),
            body: ["contentBindingContext": ["videoId": videoId]], timeout: 8
        ))
        return answer?["attestationToken"].string.flatMap { $0.isEmpty ? nil : $0 }
    }
}
