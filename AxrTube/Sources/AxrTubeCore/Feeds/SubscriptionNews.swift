import Foundation
import Observation

/// Что в подписках появилось с прошлого захода. Новым считается ролик, которого в ленте ещё не было,
/// а не просто самый верхний: YouTube иногда вставляет ролики в середину.
@MainActor @Observable
public final class SubscriptionNews {
    public static let shared = SubscriptionNews()

    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let channelId: String?
        public let channelTitle: String
        public let foundAt: Date
    }

    private struct Saved: Codable {
        var known: [String] = []
        var items: [Item] = []
        /// Когда ленту смотрели в последний раз.
        var visitedAt: Date
        var isAccount: Bool
    }

    /// Раздел «Новое» на экране: не меняется, пока человек с вкладки не ушёл.
    public private(set) var items: [Item] = []
    /// Уже побывали на экране. На диск такие больше не пишутся, а раздел пока держится.
    private var shown: Set<String> = []
    private var opened: Set<String> = []
    public private(set) var hasUnvisited = false

    private var state: Saved?
    private var known: Set<String> = []
    private let storage: SavedValue<Saved>

    private static let knownLimit = 3000
    private static let lifetime: TimeInterval = 7 * 86_400
    /// Ролик, вставленный в середину ленты, новый, только если вышел недавно: у нового канала там вся его история.
    private static let lateArrival: TimeInterval = 3 * 86_400

    public init(defaults: UserDefaults = .standard) {
        storage = SavedValue("axr.subscriptions.news.v1", in: defaults)
        state = storage.load()
        known = Set(state?.known ?? [])
        items = state?.items ?? []
        hasUnvisited = items.contains { $0.foundAt > state?.visitedAt ?? .distantPast }
    }

    public func isNew(_ id: String) -> Bool { !opened.contains(id) && items.contains { $0.id == id } }

    /// Есть ли у канала новое: по имени сверяемся, только если номера YouTube не прислал.
    public func hasNews(channel id: String, title: String) -> Bool {
        items.contains { !opened.contains($0.id) && ($0.channelId.map { $0 == id } ?? ($0.channelTitle == title)) }
    }

    /// Лента как она пришла, сверху вниз. Повторный показ той же ленты ничего не меняет.
    public func receive(_ videos: [Video], isAccount: Bool, now: Date = Date()) {
        guard !videos.isEmpty else { return }
        guard var next = state, next.isAccount == isAccount else {
            // Первое знакомство с лентой: сравнивать не с чем, поэтому нового в ней нет.
            state = Saved(known: videos.map(\.id), visitedAt: now, isAccount: isAccount)
            (known, items, shown, opened, hasUnvisited) = (Set(videos.map(\.id)), [], [], [], false)
            return save()
        }
        let lastKnown = videos.lastIndex { known.contains($0.id) } ?? -1
        var found: [Item] = []
        for (place, video) in videos.enumerated() where known.insert(video.id).inserted {
            next.known.append(video.id)
            guard !video.isShort, isFresh(video, wasSkipped: place < lastKnown, since: next.visitedAt, now: now) else { continue }
            found.append(Item(id: video.id, channelId: video.channelId, channelTitle: video.channelTitle, foundAt: now))
        }
        if next.known.count > Self.knownLimit {
            next.known.removeFirst(next.known.count - Self.knownLimit)
            known = Set(next.known)
        }
        let alive = items.filter { now.timeIntervalSince($0.foundAt) < Self.lifetime }
        guard next.known != state?.known || alive.count != items.count else { return }
        state = next
        items = found + alive
        if !found.isEmpty { hasUnvisited = true }
        save()
    }

    private func isFresh(_ video: Video, wasSkipped: Bool, since visit: Date, now: Date) -> Bool {
        let date: Date? = if let age = video.publishedTimeText.flatMap(YouTubePublicationRelativeParser.approximateAge) {
            now.addingTimeInterval(-age)
        } else {
            // Точная дата известна только днём, а не часом.
            video.publishedAt.map { $0.addingTimeInterval(86_400) }
        }
        guard let date else { return wasSkipped }
        return date > visit || wasSkipped && date > visit.addingTimeInterval(-Self.lateArrival)
    }

    /// Карточка побыла на экране.
    public func markShown(_ id: String) {
        guard items.contains(where: { $0.id == id }), shown.insert(id).inserted else { return }
        save()
    }

    /// Ролик открыли, где бы он ни встретился.
    public func markOpened(_ id: String) {
        guard isNew(id) else { return }
        opened.insert(id)
        markShown(id)
    }

    /// Лента открыта: точка на вкладке своё дело сделала.
    public func visit() { if hasUnvisited { hasUnvisited = false } }

    /// Ленту обновляют: просмотренное больше не новое.
    public func dropShown() {
        guard !shown.isEmpty else { return }
        items.removeAll { shown.contains($0.id) }
        (shown, opened) = ([], [])
        save()
    }

    /// Человек ушёл с вкладки.
    public func settle(now: Date = Date()) {
        guard state != nil else { return }
        dropShown()
        hasUnvisited = false
        state?.visitedAt = now
        save()
    }

    /// Подписки принадлежат аккаунту: после выхода помнить их нельзя.
    public func forget() {
        (state, known, items, shown, opened, hasUnvisited) = (nil, [], [], [], [], false)
        storage.defaults.removeObject(forKey: storage.key)
    }

    private func save() {
        guard var state else { return }
        state.items = items.filter { !shown.contains($0.id) }
        self.state = state
        storage.save(state)
    }

    /// Что сказать после обновления ленты.
    public static func summary(_ found: [Item]) -> String {
        guard !found.isEmpty else { return "Нового нет" }
        var names: [String] = []
        for item in found where !item.channelTitle.isEmpty && !names.contains(item.channelTitle) { names.append(item.channelTitle) }
        let rest = names.count > 3 ? " и ещё \(names.count - 3)" : ""
        let head = "Появилось новых: \(found.count)"
        return names.isEmpty ? head : head + "\n" + names.prefix(3).joined(separator: ", ") + rest
    }
}
