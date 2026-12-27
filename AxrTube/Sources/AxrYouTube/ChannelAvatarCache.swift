import Foundation

/// Resolves channel avatars missing from feed responses (TV tiles), one request
/// per channel, at most two at a time. Найденное лежит на телефоне: спрашивать о канале при каждом запуске незачем.
public actor ChannelAvatarCache {
    public static let shared = ChannelAvatarCache(file: .cachesDirectory.appending(path: "channel-avatars.json"))

    /// Каналов много, а место в памяти одно: сверх этого список начинается заново.
    static let capacity = 2_000

    private let file: URL?
    private var resolved: [String: URL]
    private var inFlight: [String: Task<URL?, Never>] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let limit = 2
    private var saving: Task<Void, Never>?

    package init(file: URL? = nil) {
        self.file = file
        resolved = file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: URL].self, from: $0) } ?? [:]
    }

    public func known(_ channelID: String) -> URL? { resolved[channelID] }

    /// После выхода из аккаунта не остаётся и следа о том, на какие каналы смотрели.
    public func forgetAll() {
        saving?.cancel()
        resolved = [:]
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private func remember(_ url: URL, for channelID: String) {
        if resolved.count >= Self.capacity { resolved = [:] }
        resolved[channelID] = url
        guard file != nil else { return }
        // Аватары приходят пачкой: пишем один раз, когда она кончилась.
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { save() }
        }
    }

    func save() {
        guard let file, let data = try? JSONEncoder().encode(resolved) else { return }
        try? data.write(to: file, options: .atomic)
    }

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
        if let url { remember(url, for: channelID) }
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
