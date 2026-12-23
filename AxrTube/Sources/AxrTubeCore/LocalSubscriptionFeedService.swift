import Foundation

struct LocalSubscriptionRefreshFailure: LocalizedError {
    let failedChannels: Int
    var errorDescription: String? { "Не удалось обновить каналов: \(failedChannels). Попробуйте ещё раз." }
}

struct LocalSubscriptionSnapshot: Sendable {
    var videos: [Video] = []
    var failures: [String: LocalSubscriptionFeedIssue] = [:]
}

/// Public Atom feeds are primary, with the existing channel provider as a fallback
/// for small libraries. Successful empty feeds are data; errors are not.
public struct LocalSubscriptionFeedService: Sendable {
    public static let shared = LocalSubscriptionFeedService()
    static let concurrentChannels = 4    // up to two parallel RSS requests per channel
    typealias Transport = @Sendable (URLRequest) async throws -> Data
    private let transport: Transport

    public init(session: TrafficSession = .shared) {
        transport = { request in
            let (data, response) = try await session.data(for: request, .catalog)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
            else { throw LocalSubscriptionFeedIssue.unavailable }
            return data
        }
    }

    init(transport: @escaping Transport) { self.transport = transport }

    /// Compatibility entry point for consumers interested only in available videos.
    public func fetchFeed(
        store: LocalSubscriptionStore = .shared, cache: LocalSubscriptionFeedCache = .shared,
        api: any YouTubeCatalog, forceRefresh: Bool = false
    ) async -> [Video] {
        (try? await load(store: store, cache: cache, api: api, forceRefresh: forceRefresh).videos) ?? []
    }

    private struct ChannelResult: Sendable {
        let index: Int
        let videos: [Video]
        var name: String?
        var issue: LocalSubscriptionFeedIssue?
    }

    func load(store: LocalSubscriptionStore = .shared, cache: LocalSubscriptionFeedCache = .shared,
              api: any YouTubeCatalog, forceRefresh: Bool) async throws -> LocalSubscriptionSnapshot {
        let channels = await store.allChannels()
        try Task.checkCancellation()
        await cache.retainChannels(Set(channels.map(\.id)))
        let rssOnly = channels.count >= 125
        var slots = [ChannelResult?](repeating: nil, count: channels.count)
        try await withThrowingTaskGroup(of: ChannelResult.self) { group in
            var next = 0
            func enqueue() {
                let i = next
                next += 1
                group.addTask {
                    try Task.checkCancellation()
                    let channel = channels[i]
                    switch await cache.begin(channel.id, force: forceRefresh) {
                    case .fresh(let videos): return ChannelResult(index: i, videos: videos)
                    case .fetch(let id):
                        do {
                            let result = try await fetchChannel(channel.id, rssOnly: rssOnly,
                                                                forceRefresh: forceRefresh, api: api)
                            try Task.checkCancellation()
                            let stored = await cache.commit(result.videos, channel: channel.id, attempt: id)
                            return ChannelResult(index: i, videos: result.videos,
                                                 name: stored ? result.title : nil)
                        } catch {
                            let previous = await cache.finishWithoutWrite(channel.id, attempt: id)
                            try Self.propagateCancellation(error)
                            return ChannelResult(index: i, videos: previous ?? [],
                                                 issue: (error as? LocalSubscriptionFeedIssue) ?? .unavailable)
                        }
                    }
                }
            }
            for _ in 0..<min(Self.concurrentChannels, channels.count) { enqueue() }
            while let result = try await group.next() {
                try Task.checkCancellation()
                slots[result.index] = result
                if next < channels.count { enqueue() }
            }
        }

        var snapshot = LocalSubscriptionSnapshot()
        var seen = Set<String>()
        // Interleaved responses must not reshuffle the list. Keep the followed-channel
        // order and the provider's order within each channel. Presentation may sort by date.
        for result in slots.compactMap({ $0 }) {
            try Task.checkCancellation()
            let channel = channels[result.index]
            snapshot.videos.append(contentsOf: result.videos.filter { seen.insert($0.id).inserted })
            if let issue = result.issue { snapshot.failures[channel.id] = issue }
            if let name = result.name, !name.isEmpty, name != channel.title {
                await store.updateMetadata(channelId: channel.id, title: name, thumbnailURL: nil)
            }
        }
        return snapshot
    }

    private static func propagateCancellation(_ error: Error) throws {
        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
            throw CancellationError()
        }
    }

    private func fetchChannel(_ channel: String, rssOnly: Bool, forceRefresh: Bool,
                              api: any YouTubeCatalog) async throws -> ChannelFeed {
        do {
            async let shorts = fetchRSS(ChannelFeed.address(channel, .shorts), channel, forceRefresh)
            let uploads: ChannelFeed
            do {
                uploads = try await fetchRSS(ChannelFeed.address(channel), channel, forceRefresh)
            } catch {
                try Self.propagateCancellation(error)
                let firstError = error as? LocalSubscriptionFeedIssue
                do {
                    uploads = try await fetchRSS(ChannelFeed.address(channel, .channel), channel, forceRefresh)
                } catch {
                    try Self.propagateCancellation(error)
                    if firstError == .invalidFeed { throw LocalSubscriptionFeedIssue.invalidFeed }
                    throw error
                }
            }
            // Shorts metadata is optional. Never discard a valid uploads response
            // because a channel has no public Shorts playlist.
            let shortIDs = Set((try? await shorts)?.videos.map(\.id) ?? [])
            try Task.checkCancellation()
            guard !shortIDs.isEmpty else { return uploads }
            return ChannelFeed(title: uploads.title, videos: uploads.videos.map { video in
                var copy = video
                if shortIDs.contains(copy.id) { copy.isShort = true }
                return copy
            })
        } catch {
            try Self.propagateCancellation(error)
            let rssIssue = (error as? LocalSubscriptionFeedIssue) ?? .unavailable
            guard !rssOnly else { throw rssIssue }
            do {
                let group = try await api.channelVideos(channel, after: nil)
                try Task.checkCancellation()
                // The fallback's generic renderer cannot differentiate a real empty
                // channel from an unrecognized page. Only a valid Atom feed proves empty.
                guard !group.videos.isEmpty else { throw rssIssue }
                return ChannelFeed(title: nil, videos: group.videos)
            } catch {
                try Self.propagateCancellation(error)
                throw rssIssue
            }
        }
    }

    private func fetchRSS(_ url: URL, _ id: String, _ force: Bool) async throws -> ChannelFeed {
        try Task.checkCancellation()
        let request = URLRequest(url: url, cachePolicy: force ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy,
                                 timeoutInterval: 12)
        let data = try await transport(request)
        try Task.checkCancellation()
        return try ChannelFeed.whole(data, channel: id)
    }
}
