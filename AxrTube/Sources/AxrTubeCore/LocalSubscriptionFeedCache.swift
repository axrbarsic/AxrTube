import Foundation

/// Freshness and retention are distinct: an expired entry is not a cache hit,
/// but remains the last known good response if the source is temporarily offline.
public actor LocalSubscriptionFeedCache {
    public static let shared = LocalSubscriptionFeedCache()
    static let ttl: TimeInterval = 15 * 60

    enum Read: Sendable { case fresh([Video]), fetch(UUID) }
    private struct Entry { let videos: [Video]; let date: Date }
    private var entries: [String: Entry] = [:]
    private var attempts: [String: UUID] = [:]
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = Date.init) { self.now = now }

    public func videos(for channelId: String) -> [Video]? {
        guard let entry = entries[channelId], now().timeIntervalSince(entry.date) < Self.ttl else { return nil }
        return entry.videos
    }

    public func store(videos: [Video], for channelId: String) {
        attempts[channelId] = nil
        entries[channelId] = Entry(videos: videos, date: now())
    }

    func begin(_ channel: String, force: Bool) -> Read {
        if !force, let fresh = videos(for: channel) { return .fresh(fresh) }
        let id = UUID()
        attempts[channel] = id
        return .fetch(id)
    }

    /// Only the latest non-cancelled request may replace the snapshot.
    func commit(_ videos: [Video], channel: String, attempt: UUID) -> Bool {
        guard !Task.isCancelled, attempts[channel] == attempt else { return false }
        store(videos: videos, for: channel)
        return true
    }

    func finishWithoutWrite(_ channel: String, attempt: UUID) -> [Video]? {
        if attempts[channel] == attempt { attempts[channel] = nil }
        return entries[channel]?.videos
    }

    func retainChannels(_ ids: Set<String>) {
        entries = entries.filter { ids.contains($0.key) }
        attempts = attempts.filter { ids.contains($0.key) }
    }

    public func invalidate(channelId: String) { entries[channelId] = nil; attempts[channelId] = nil }
    public func invalidateAll() { entries.removeAll(); attempts.removeAll() }
}
