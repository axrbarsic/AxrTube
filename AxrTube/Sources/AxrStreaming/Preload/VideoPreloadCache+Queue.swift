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
            case .metered: 1
            case .fast: 2
            }
        }
    }

    /// Столько карточек помещается на экране: что ушло за край, готовить уже незачем.
    static let queueLimit = 8

    /// Подготовить ролик в фоне. Повторный вызов только поднимает его в очереди.
    public func prefetch(_ id: String, categories: Set<SponsorSegment.Category>, priority: PrefetchPriority = .visible) {
        guard PlaybackPolicy.current.allows(.preload), !isSilent,
              !Self.isPlaylist(id), !hasFreshPlayer(id), running[id] == nil else { return }
        if let index = waiting.firstIndex(where: { $0.id == id }) {
            guard waiting[index].priority < priority else { return }
            waiting.remove(at: index)
        } else if waiting.count >= Self.queueLimit {
            // Уступает самая давняя из наименее важных: человек её уже пролистал.
            waiting.remove(at: waiting.firstIndex { $0.priority == waiting.last?.priority } ?? 0)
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

    /// YouTube отказал: догадки о том, что откроет человек, такого риска не стоят.
    private var isSilent: Bool { pace.pausedUntil.map { $0 > .now } ?? false }

    /// Отказ на заблокированный адрес продлевается каждым новым вопросом, поэтому очередь выбрасывается целиком.
    func noteRefusal(_ error: any Error) {
        guard DownloadPace.isRefusal(error) else { return }
        pace.refused()
        waiting = []
        preloadLog.error("YouTube отказал, подготовка роликов молчит до \(pace.pausedUntil?.formatted(date: .omitted, time: .shortened) ?? "")")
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
        let turn = order.priority == .nextInQueue ? 0 : pace.addressTurn()
        if turn > 0 { try? await Task.sleep(for: .seconds(turn)) }
        guard !Task.isCancelled, !isSilent, order.generation == generation else { return }
        // Карточку на экране откроют, скорее всего, не эту, поэтому ей хватает адреса потока. «Похожие», отметки
        // и концовку заранее получает только ролик, который точно будет следующим.
        let id = order.id, started = Date.now, isCertain = order.priority == .nextInQueue
        let request = requestPlayer(id), withCards = isCertain && connection == .fast
        async let next = isCertain ? try? await api.fetchNextInfo(videoId: id) : nil
        async let cards = withCards ? try? await api.fetchEndCards(videoId: id) : nil
        async let segments = sponsorBlock.fetchSegments(videoId: id, categories: order.categories)
        let (player, foundNext, foundCards, foundSegments) = await (request.value, next, cards, segments)

        guard !Task.isCancelled, order.generation == generation else { return }
        if let player { save(player, for: id) }
        save(tracking: player?.trackingURLs, next: foundNext, for: id, generation: order.generation)
        if let foundCards { save(foundCards, for: id) }
        if let foundSegments { save(foundSegments, for: id) }
        let spent = Date.now.timeIntervalSince(started).formatted(.number.precision(.fractionLength(2)))
        preloadLog.notice("Подготовлен \(id) за \(spent) с, поток: \(player != nil)")
    }
}
