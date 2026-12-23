import Foundation
import os

/// Finishes saved videos after the player moves on, including every required
/// rendition and init/key file. Uses the saved variant when refreshing its
/// expiring YouTube URLs.
public actor PinnedStreamCompleter {
    public static let shared = PinnedStreamCompleter(cache: .shared, proxy: .shared)

    public typealias Resolver = @Sendable (String) async -> StreamSource?
    public typealias Pending = @Sendable () async -> [String]
    public typealias Report = @Sendable (String, Double, Bool) async -> Void
    public typealias GuardedReport = @Sendable (String, UUID, Double, Bool) async -> Void
    public typealias AllowsMobileVideo = @Sendable () async -> Bool
    public typealias NetworkState = @Sendable () -> (available: Bool, mobile: Bool)

    let cache: StreamSegmentCache
    let proxy: HLSCachingProxy
    let http: TrafficSession
    let network: NetworkState
    let log = Logger(subsystem: appSubsystem, category: "StreamCache")
    private var loop: Task<Void, Never>?
    private var wakeGeneration: UInt = 0
    private var resolver: Resolver?
    var lightResolver: LightResolver?
    private var retryAfter: [String: (generation: UUID, date: Date)] = [:]
    /// Сколько раз подряд ролик не дался.
    private var failures: [String: Int] = [:]

    /// Минута, две, четыре… и не чаще раза в час: недоступный ролик незачем спрашивать без конца.
    static func pause(afterFailures count: Int) -> TimeInterval { min(60 * pow(2, Double(max(count - 1, 0))), 3600) }

    public init(cache: StreamSegmentCache, proxy: HLSCachingProxy, configuration: URLSessionConfiguration = .default,
                network: @escaping NetworkState = {
                    (NetworkPathObserver.shared.isAvailable, NetworkPathObserver.shared.isMobile)
                }) {
        self.cache = cache
        self.proxy = proxy
        self.network = network
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        http = TrafficSession(configuration: configuration)
    }

    public func setResolver(_ resolver: @escaping Resolver) { self.resolver = resolver }

    public func suspendTransfers() async {
        let active = loop
        active?.cancel()
        await active?.value
    }

    /// Pending must include ineligible saves as well: the loop can then resume
    /// automatically when Wi-Fi returns, not only on a later app launch.
    public func start(pending: @escaping Pending, allowsMobileVideo: @escaping AllowsMobileVideo = { true },
                      report: @escaping Report) {
        startVerified(pending: pending, allowsMobileVideo: allowsMobileVideo) { id, _, progress, complete in
            await report(id, progress, complete)
        }
    }

    public func startVerified(pending: @escaping Pending, allowsMobileVideo: @escaping AllowsMobileVideo,
                              report: @escaping GuardedReport) {
        wakeGeneration &+= 1
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.run(pending: pending, allowsMobileVideo: allowsMobileVideo, report: report)
        }
    }

    enum Outcome { case complete, deferred, failed }

    private func run(pending: Pending, allowsMobileVideo: @escaping AllowsMobileVideo, report: GuardedReport) async {
        defer { loop = nil }
        while !Task.isCancelled {
            let generation = wakeGeneration
            let ids = await pending()
            if ids.isEmpty {
                if generation == wakeGeneration { return }
                continue
            }
            let pendingIDs = Set(ids)
            retryAfter = retryAfter.filter { pendingIDs.contains($0.key) }
            let active = await proxy.activeVideoID
            let now = Date()
            if let active, pendingIDs.contains(active), await isLight(active) { await proxy.keepWholeTrack(active) }
            var nextJob: (String, UUID)?
            if network().available {
                for id in ids where id != active {
                    guard let pin = await cache.pinGeneration(id) else { continue }
                    if let retry = retryAfter[id], retry.generation == pin, retry.date > now { continue }
                    nextJob = (id, pin)
                    break
                }
            }
            guard let (id, pin) = nextJob else {
                try? await Task.sleep(for: .seconds(3))
                continue
            }
            switch await complete(id, pin: pin, allowsMobileVideo: allowsMobileVideo, report: report) {
            case .complete:
                (retryAfter[id], failures[id]) = (nil, nil)
            case .failed:
                failures[id, default: 0] += 1
                retryAfter[id] = (pin, Date().addingTimeInterval(Self.pause(afterFailures: failures[id] ?? 1)))
            case .deferred:
                // Don't starve later audio saves when the first video is on hold.
                retryAfter[id] = (pin, Date().addingTimeInterval(2))
            }
        }
    }

    private func complete(_ video: String, pin: UUID, allowsMobileVideo: @escaping AllowsMobileVideo, report: GuardedReport) async -> Outcome {
        if await isLight(video) { return await completeLight(video, pin: pin, report: report) }
        let audioOnly = await cache.named(video: video, name: PinnedStreamLibrary.audioOnlyMarker)
            .flatMap { String(data: $0, encoding: .utf8) } == "1"
        let allowsMobile = await allowsMobileVideo()
        guard network().available, audioOnly || allowsMobile || !network().mobile else { return .deferred }

        let metadataAllowed: @Sendable () async -> Bool = { [cache, proxy, network] in
            guard !Task.isCancelled, await cache.pinGeneration(video) == pin, await proxy.activeVideoID != video else { return false }
            let path = network()
            let mobileAllowed = audioOnly ? true : await allowsMobileVideo()
            return path.available && (!path.mobile || mobileAllowed)
        }
        let videoAllowed: @Sendable () async -> Bool = { [network] in
            guard await metadataAllowed() else { return false }
            if !network().mobile { return true }
            return await allowsMobileVideo()
        }
        var manifest = await PinnedStreamManifest.read(video, cache: cache)
        if manifest == nil {
            guard await reloadManifest(video, pin: pin, audioOnly: audioOnly, allowsMobile: audioOnly || allowsMobile,
                                       mayContinue: metadataAllowed) else { return await metadataAllowed() ? .failed : .deferred }
            manifest = await PinnedStreamManifest.read(video, cache: cache)
        }
        let needsAnyVideo: @Sendable (PinnedStreamManifest) -> Bool = { $0.tracks.contains { !$0.isAudio } }
        for attempt in 0..<2 {
            guard let current = manifest else { return .failed }
            if needsAnyVideo(current), !(await videoAllowed()) { return .deferred }
            guard await metadataAllowed() else { return .deferred }
            let (cachedProgress, alreadyComplete) = await current.state(video, cache: cache)
            if alreadyComplete {
                guard await cache.pinGeneration(video) == pin else { return .deferred }
                await report(video, pin, cachedProgress, true)
                return .complete
            }
            for track in current.tracks {
                let check = track.isAudio ? metadataAllowed : videoAllowed
                let canUseMobile = track.isAudio || allowsMobile
                guard await check() else { return .deferred }
                let finishedTrack = await download(video, pin: pin, track: track, manifest: current,
                                                   allowsMobile: canUseMobile, mayContinue: check, report: report)
                if !finishedTrack { break }
            }
            guard await metadataAllowed() else { return .deferred }
            let (progress, complete) = await current.state(video, cache: cache)
            guard await cache.pinGeneration(video) == pin else { return .deferred }
            await report(video, pin, progress, complete)
            if complete { log.notice("[pinned] \(video) complete"); return .complete }
            guard attempt == 0 else { return .failed }
            if needsAnyVideo(current), !(await videoAllowed()) { return .deferred }
            guard await reloadManifest(video, pin: pin, audioOnly: audioOnly, allowsMobile: audioOnly || allowsMobile,
                                       mayContinue: metadataAllowed) else { return .failed }
            manifest = await PinnedStreamManifest.read(video, cache: cache)
        }
        return .failed
    }

    private func reloadManifest(_ video: String, pin: UUID, audioOnly: Bool, allowsMobile: Bool,
                                mayContinue: @escaping @Sendable () async -> Bool) async -> Bool {
        guard await mayContinue(), let resolver, let source = await resolver(video),
              await mayContinue() else { return false }
        let previous = await cache.named(video: video, name: "variant").flatMap { String(data: $0, encoding: .utf8) }
        await proxy.prefetchHead(videoID: video, masterURL: source.master, headers: source.headers,
                                 preferredMaxHeight: nil, seconds: 0, audioOnly: audioOnly, preferredRendition: previous,
                                 fileMaster: source.fileMaster,
                                 expectedPin: pin, allowsMobileNetwork: allowsMobile, mayContinue: mayContinue)
        guard await mayContinue() else { return false }
        return await PinnedStreamManifest.read(video, cache: cache) != nil
    }

    private enum Piece: Sendable {
        case resource(String, URL)
        case segment(Int, URL)

        var url: URL {
            switch self { case .resource(_, let url), .segment(_, let url): url }
        }
    }

    private func download(_ video: String, pin: UUID, track: PinnedStreamManifest.Track,
                          manifest: PinnedStreamManifest, allowsMobile: Bool,
                          mayContinue: @escaping @Sendable () async -> Bool, report: GuardedReport) async -> Bool {
        let done = await cache.cachedIndices(video: video, rendition: track.key)
        var pieces: [Piece] = []
        for resource in track.resources {
            let name = HLSPlaylistText.resourceName(resource, rendition: track.key)
            if !(await cache.hasNamed(video: video, name: name)) { pieces.append(.resource(name, resource)) }
        }
        for index in track.segments.indices where !done.contains(index) { pieces.append(.segment(index, track.segments[index])) }

        return await withTaskGroup(of: Bool.self, returning: Bool.self) { group in
            var iterator = pieces.makeIterator()
            func add() {
                guard let piece = iterator.next() else { return }
                group.addTask { [http, cache] in
                    guard await mayContinue() else { return false }
                    let request = HLSCachingProxy.originRequest(piece.url, headers: manifest.source.headers,
                                                                 allowsMobileNetwork: allowsMobile)
                    guard let (data, response) = try? await http.data(for: request, .download), !data.isEmpty,
                          let code = (response as? HTTPURLResponse)?.statusCode, (200...299).contains(code),
                          await mayContinue() else { return false }
                    switch piece {
                    case .resource(let name, _):
                        return await cache.storeNamed(data, video: video, name: name, expectedPin: pin)
                    case .segment(let index, _):
                        return await cache.storeSegment(data, video: video, rendition: track.key, index: index, expectedPin: pin)
                    }
                }
            }
            for _ in 0..<StreamCachePolicy.prefetchConnections { add() }
            var stored = 0
            for await ok in group {
                // Failures are retried with fresh URLs/backoff, not a tight
                // loop issuing every remaining request on a full disk.
                guard ok, await mayContinue() else {
                    group.cancelAll()
                    return false
                }
                stored += 1
                if stored % 12 == 0 {
                    let (progress, _) = await manifest.state(video, cache: cache)
                    if await mayContinue() { await report(video, pin, progress, false) }
                }
                add()
            }
            return true
        }
    }
}
