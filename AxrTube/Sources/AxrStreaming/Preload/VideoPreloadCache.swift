import Foundation
import Network

let preloadLog = AppLog(category: "PreloadCache")

/// Помнит ответы YouTube о последних роликах и заранее готовит те, что на экране,
/// чтобы нажатие на карточку открывало ролик без ожидания.
public actor VideoPreloadCache {
    public static let shared = VideoPreloadCache()

    /// Сколько ответ остаётся свежим.
    package enum Lifetime {
        /// YouTube отзывает адреса потока примерно через шесть часов.
        static let player: TimeInterval = 5.5 * 3_600
        /// Адреса отметок привязаны ко входу, он обновляется раз в час.
        static let tracking: TimeInterval = 3_600
        static let next: TimeInterval = 20 * 60
        static let endCards: TimeInterval = 4 * 3_600
        static let segments: TimeInterval = 2 * 3_600
    }

    struct Timed<Value: Sendable>: Sendable {
        let value: Value
        let expires: Date

        init(_ value: Value, for lifetime: TimeInterval) {
            (self.value, expires) = (value, Date(timeIntervalSinceNow: lifetime))
        }

        /// С диска: возраст неизвестен, поэтому считаем устаревшим.
        init(old value: Value) {
            (self.value, expires) = (value, .distantPast)
        }

        var isFresh: Bool { expires > .now }
        var fresh: Value? { isFresh ? value : nil }
        var saved: PreparedVideo.Saved<Value> { .init(value: value, isStale: !isFresh) }
    }

    struct Record {
        var player: Timed<PlayerInfo>?
        var tracking: Timed<PlaybackTrackingURLs>?
        var next: Timed<NextInfo>?
        var endCards: Timed<[EndCard]>?
        var segments: Timed<[SponsorSegment]>?
    }

    static let capacity = 30

    let api: InnerTubeAPI
    let sponsorBlock: SponsorBlockService
    private let disk: VideoDiskCache
    private let network = NWPathMonitor()

    private var records: [String: Record] = [:]
    /// От давно не нужных к последним.
    private var recent: [String] = []
    private(set) var generation: UInt64?

    // Очередь подготовки, см. VideoPreloadCache+Queue.
    var waiting: [Order] = []
    var running: [String: Task<Void, Never>] = [:]
    var workers = 0
    var connection: Connection = .fast
    var pace = DownloadPace(addressGap: 0.5)
    private var requests: [String: Task<PlayerInfo?, Never>] = [:]

    package init(api: InnerTubeAPI = InnerTubeAPI(), sponsorBlock: SponsorBlockService = SponsorBlockService(),
                 disk: VideoDiskCache = VideoDiskCache()) {
        (self.api, self.sponsorBlock, self.disk) = (api, sponsorBlock, disk)
        network.pathUpdateHandler = { [weak self] path in
            let connection = Connection(path)
            Task { await self?.connectionChanged(connection) }
        }
        network.start(queue: .global(qos: .background))
    }

    deinit { network.cancel() }

    // MARK: Чтение

    public func prepared(_ id: String) -> PreparedVideo {
        use(id)
        change(id) { record in
            record.next = record.next ?? disk.load(NextInfo.self, id, .next).map(Timed.init(old:))
            record.endCards = record.endCards ?? disk.load([EndCard].self, id, .endCards).map(Timed.init(old:))
            record.segments = record.segments ?? disk.load([SponsorSegment].self, id, .segments).map(Timed.init(old:))
        }
        let record = records[id] ?? Record()
        return PreparedVideo(player: record.player?.fresh, tracking: record.tracking?.fresh, next: record.next?.saved,
                             endCards: record.endCards?.saved, segments: record.segments?.saved)
    }

    func hasFreshPlayer(_ id: String) -> Bool { records[id]?.player?.isFresh == true }

    /// Ответ, который уже запрошен подготовкой: второй такой же запрос не нужен.
    public func pendingPlayer(_ id: String) -> Task<PlayerInfo?, Never>? { requests[id] }

    func requestPlayer(_ id: String) -> Task<PlayerInfo?, Never> {
        if let pending = requests[id] { return pending }
        let request = Task(priority: .userInitiated) { () -> PlayerInfo? in
            var info: PlayerInfo?
            do { info = try await api.fetchPlayerInfoAhead(videoId: id) } catch { noteRefusal(error) }
            // После выхода из аккаунта здесь может стоять уже новый запрос.
            if !Task.isCancelled { requests[id] = nil }
            return info
        }
        requests[id] = request
        return request
    }

    // MARK: Запись

    public func save(_ player: PlayerInfo, for id: String) {
        change(id) { $0.player = Timed(player, for: Lifetime.player) }
        use(id)
    }

    public func save(_ next: NextInfo, for id: String) {
        change(id) { $0.next = Timed(next, for: Lifetime.next) }
        disk.save(next, id, .next)
        use(id)
    }

    public func save(_ cards: [EndCard], for id: String) {
        change(id) { $0.endCards = Timed(cards, for: Lifetime.endCards) }
        disk.save(cards, id, .endCards)
        use(id)
    }

    public func save(_ segments: [SponsorSegment], for id: String) {
        change(id) { $0.segments = Timed(segments, for: Lifetime.segments) }
        disk.save(segments, id, .segments)
        use(id)
    }

    /// Данные аккаунта. `false`, если за время запроса вход сменился: чужое не сохраняем.
    @discardableResult
    public func save(tracking: PlaybackTrackingURLs?, next: NextInfo? = nil, for id: String, generation: UInt64?) -> Bool {
        guard generation == self.generation else { return false }
        change(id) { $0.tracking = tracking.map { Timed($0, for: Lifetime.tracking) } }
        if let next { save(next, for: id) }
        use(id)
        return true
    }

    // MARK: Забывание

    /// YouTube отказал по сохранённому адресу.
    public func forgetPlayer(_ id: String) {
        records[id]?.player = nil
    }

    /// Вход обновился: прежние адреса отметок больше не действуют.
    public func forgetTracking() {
        for id in records.keys { records[id]?.tracking = nil }
    }

    public func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async {
        if let generation, snapshot.generation <= generation { return }
        generation = snapshot.generation
        await api.applyAuthSnapshot(snapshot)
        if snapshot.accessToken == nil { forgetAccount() }
    }

    /// После выхода не должно остаться ни отметок, ни оценок, ни адресов прежнего входа.
    public func forgetAccount() {
        waiting = []
        for task in running.values { task.cancel() }
        for task in requests.values { task.cancel() }
        (running, requests) = ([:], [:])
        for id in records.keys {
            change(id) { ($0.player, $0.tracking, $0.next) = (nil, nil, nil) }
        }
        disk.removeAll()
        Task { await ChannelAvatarCache.shared.forgetAll() }
    }

    private func change(_ id: String, _ edit: (inout Record) -> Void) {
        edit(&records[id, default: Record()])
    }

    private func use(_ id: String) {
        recent.removeAll { $0 == id }
        recent.append(id)
        guard recent.count > Self.capacity else { return }
        let old = recent.removeFirst()
        records[old] = nil
        running.removeValue(forKey: old)?.cancel()
    }
}
