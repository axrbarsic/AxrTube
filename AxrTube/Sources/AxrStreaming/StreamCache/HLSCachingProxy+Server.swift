import Foundation

// Живучесть сервера на телефоне.
extension HLSCachingProxy {
    /// Call when the app returns to the foreground.
    public func ensureServerAlive() async {
        guard session != nil else { return }
        _ = await checkedServerPort()
    }

    /// Rebind only the loopback endpoint of the same installed session. Some
    /// listener restarts cannot reclaim the old port; an old asset URL then
    /// cannot reach the cache, even when every media segment is on disk.
    public func checkedLocalPlaybackURL(for url: URL) async -> URL? {
        guard url.scheme == "http", isProxied(url), let port = await checkedServerPort(), isProxied(url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.port = Int(port)
        return components.url
    }

    /// Адрес для нового подключения, если с начала сеанса сервер перезапускали; `nil` — всё по-прежнему работает.
    public func revivedPlaybackURL(for url: URL) async -> URL? {
        guard let fresh = await checkedLocalPlaybackURL(for: url), let starts = server?.starts,
              session?.serverStart != starts else { return nil }
        session?.serverStart = starts
        return fresh
    }

    func checkedServerPort() async -> UInt16? {
        if let checking = serverHealthTask { return await checking.value }
        guard let server else { return nil }
        let checking = Task { await server.ensureAlive() }
        serverHealthTask = checking
        defer { serverHealthTask = nil }
        return await checking.value
    }
}
