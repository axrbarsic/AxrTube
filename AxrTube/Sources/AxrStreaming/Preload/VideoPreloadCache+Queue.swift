import Foundation
import Network

extension VideoPreloadCache {
    struct Order: Sendable {
        let id: String
        let categories: Set<SponsorSegment.Category>
        let priority: PrefetchPriority
        let generation: UInt64?
    }

    /// Насколько щедро можно качать заранее.
    enum Connection: Sendable {
        case none, metered, fast

        init(_ path: NWPath) {
            self = path.status != .satisfied ? .none : path.isExpensive || path.isConstrained ? .metered : .fast
        }

        var workers: Int {
            switch self {
            case .none: 0
            case .metered: 2
            case .fast: 5
            }
        }
    }

    static let queueLimit = 20

    /// Подготовить ролик в фоне. Повторный вызов только поднимает его в очереди.
    public func prefetch(_ id: String, categories: Set<SponsorSegment.Category>, priority: PrefetchPriority = .visible) {
        guard PlaybackPolicy.current.allows(.preload),
              !Self.isPlaylist(id), !hasFreshPlayer(id), running[id] == nil else { return }
        if let index = waiting.firstIndex(where: { $0.id == id }) {
            guard waiting[index].priority < priority else { return }
            waiting.remove(at: index)
        } else if waiting.count >= Self.queueLimit {
            waiting.removeLast()
        }
        let place = waiting.firstIndex { $0.priority < priority } ?? waiting.endIndex
        waiting.insert(Order(id: id, categories: categories, priority: priority, generation: generation), at: place)
        startWorkers()
    }

    func connectionChanged(_ new: Connection) {
        connection = new
        startWorkers()
    }

    private static func isPlaylist(_ id: String) -> Bool {
        id == "WL" || id == "LL" || id.hasPrefix("PL")
    }

    private func startWorkers() {
        while workers < connection.workers, !waiting.isEmpty {
            let order = waiting.removeFirst()
            workers += 1
            running[order.id] = Task(priority: .background) {
                await TrafficSession.$scope.withValue(.preload) { await prepare(order) }
                // Отменённую работу уже убрали, на её месте может стоять новая.
                if !Task.isCancelled { running[order.id] = nil }
                workers -= 1
                startWorkers()
            }
        }
    }

    private func prepare(_ order: Order) async {
        guard !Task.isCancelled, order.generation == generation else { return }
        let id = order.id, started = Date.now, withCards = connection == .fast
        let request = requestPlayer(id)
        async let next = try? await api.fetchNextInfo(videoId: id)
        async let cards = withCards ? try? await api.fetchEndCards(videoId: id) : nil
        async let segments = sponsorBlock.fetchSegments(videoId: id, categories: order.categories)
        let (player, foundNext, foundCards, foundSegments) = await (request.value, next, cards, segments)

        guard !Task.isCancelled, order.generation == generation else { return }
        if let player { save(player, for: id) }
        save(tracking: player?.trackingURLs, next: foundNext, for: id, generation: order.generation)
        if let foundCards { save(foundCards, for: id) }
        if let foundSegments { save(foundSegments, for: id) }
        let spent = Date.now.timeIntervalSince(started).formatted(.number.precision(.fractionLength(2)))
        preloadLog.notice("Подготовлен \(id, privacy: .public) за \(spent, privacy: .public) с, поток: \(player != nil, privacy: .public)")
    }
}
