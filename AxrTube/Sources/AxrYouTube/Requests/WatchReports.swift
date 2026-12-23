import Foundation

/// Отметки о просмотре: благодаря им ролик попадает в историю аккаунта.
extension InnerTubeAPI {
    /// Случайный код одного просмотра. Все отметки о нём идут с одним и тем же кодом.
    public static func generateCPN() -> String {
        let letters = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-"
        return String((0..<16).compactMap { _ in letters.randomElement() })
    }

    /// Адреса отметок, привязанные к аккаунту. Их выдаёт только сайт: в ответах
    /// `googleapis.com` этих полей нет.
    public func fetchAuthenticatedTrackingURLs(videoId: String) async -> PlaybackTrackingURLs? {
        guard authToken != nil || sapisid != nil else { return nil }
        return await trackingURLs(videoId, signature: .site)
    }

    /// То же для конкретного ключа. В состояние клиента он не попадает: пока шёл запрос,
    /// пользователь мог выйти из аккаунта.
    public func fetchAuthenticatedTrackingURLs(videoId: String, usingToken token: String) async -> PlaybackTrackingURLs? {
        await trackingURLs(videoId, signature: .siteToken(token))
    }

    private func trackingURLs(_ videoId: String, signature: Signature) async -> PlaybackTrackingURLs? {
        (try? await askPlayer(videoId, as: .webSafari, signature: signature, for: .watchHistory)).flatMap(PlayerReader.tracking)
    }

    public func reportPlaybackStarted(videoId: String, cpn: String, trackingURLs: PlaybackTrackingURLs?) async {
        await report(to: trackingURLs?.playbackURL ?? Self.reportURL("playback", videoId), [
            ("ver", "2"), ("cpn", cpn), ("docid", videoId), ("cmt", "0"),
        ])
    }

    /// Просмотрен отрезок от `segmentStart` до `segmentEnd`, в секундах.
    public func reportWatchtime(
        videoId: String, cpn: String, trackingURLs: PlaybackTrackingURLs?, segmentStart: TimeInterval, segmentEnd: TimeInterval
    ) async {
        let start = String(format: "%.3f", segmentStart), end = String(format: "%.3f", segmentEnd)
        await report(to: trackingURLs?.watchtimeURL ?? Self.reportURL("watchtime", videoId), [
            ("ver", "2"), ("cpn", cpn), ("docid", videoId), ("cmt", end), ("st", start), ("et", end),
        ])
    }

    /// Адрес на случай, когда YouTube не прислал своего. Без `c` отметка не засчитывается.
    static func reportURL(_ kind: String, _ videoId: String) -> URL {
        URL(string: "\(site)/api/stats/\(kind)")!.appending(queryItems: [
            URLQueryItem(name: "ns", value: "yt"), URLQueryItem(name: "el", value: "detailpage"),
            URLQueryItem(name: "docid", value: videoId), URLQueryItem(name: "c", value: ClientProfile.tv.name),
        ])
    }

    /// Значения, которые YouTube уже вписал в адрес, не трогаем: он их сверяет.
    private func report(to address: URL, _ values: [(String, String)]) async {
        let known = Set(URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name) ?? [])
        var request = URLRequest(url: address.appending(queryItems: values.filter { !known.contains($0.0) }.map(URLQueryItem.init)))
        request.setValue(ClientProfile.iOS.userAgent, forHTTPHeaderField: "User-Agent")
        if let authToken { request.setValue("Bearer " + authToken, forHTTPHeaderField: "Authorization") }
        for attempt in 1...2 {
            do {
                let (_, response) = try await session.data(for: request, .watchHistory)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return tubeLog.notice("watch report \(address.lastPathComponent, privacy: .public): \(status, privacy: .public)")
            } catch {
                tubeLog.notice("watch report failed, attempt \(attempt, privacy: .public): \(error.localizedDescription, privacy: .public)")
                if Task.isCancelled { return }
            }
        }
    }
}
