import Foundation

/// Resolves channel avatars missing from feed responses (TV tiles), one request
/// per channel, at most four at a time, cached for the app session.
public actor ChannelAvatarCache {
    public static let shared = ChannelAvatarCache()

    private var resolved: [String: URL] = [:]
    private var inFlight: [String: Task<URL?, Never>] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let limit = 4

    public func avatar(for channelID: String, fetch: @escaping @Sendable () async -> URL?) async -> URL? {
        if let known = resolved[channelID] { return known }
        if let task = inFlight[channelID] { return await task.value }
        let task = Task<URL?, Never> { [weak self] in
            guard let self else { return nil }
            await self.acquire()
            let url = await fetch()
            await self.release()
            return url
        }
        inFlight[channelID] = task
        let url = await task.value
        inFlight[channelID] = nil
        // Неудачу не запоминаем: на слабой сети буква вместо аватара осталась бы до перезапуска.
        if let url { resolved[channelID] = url }
        return url
    }

    private func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}
