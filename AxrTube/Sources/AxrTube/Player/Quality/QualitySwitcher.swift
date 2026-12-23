import AVFoundation
import AxrTubeCore
import Observation

private let log = AppLog(category: "Quality")

/// То, что смене качества нужно от плеера.
@MainActor
protocol QualitySwitchHost: AnyObject {
    /// Источник, который можно собрать заново; `nil` — менять качество не у чего.
    var reloadableSource: ResolvedStream? { get }
    var currentTime: TimeInterval { get }
    var streamsAudioOnlyNow: Bool { get }
    var usesAirPlayRoute: Bool { get }
    var latestExplicitSeek: (sequence: UInt, target: TimeInterval)? { get }
    /// Пока новый элемент не готов, часы плеера показывают чужое время.
    var isQualityChangePending: Bool { get set }

    func noteConfiguredProxy(_ url: URL, audioOnly: Bool)
    func qualityDidSwitch(_ item: AVPlayerItem, at position: TimeInterval)
    func qualityDidFail(_ error: Error, quality: AppSettings.VideoQuality, wasLimited: Bool) async
}

/// Собирает элемент плеера заново: в другом качестве или другом режиме.
@MainActor
@Observable
final class QualitySwitcher {
    var formats: [VideoFormat] = []
    /// Выбранное качество; сбрасывается, если оно не открылось.
    var selected: VideoFormat?
    /// Что просил пользователь: видно и тогда, когда просьба не удалась.
    private(set) var wantedLabel = ""

    @ObservationIgnored weak var host: (any QualitySwitchHost)?
    @ObservationIgnored private let engine: any PlaybackItemHost
    @ObservationIgnored private var isLimited = false
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var attempt: UInt = 0
    @ObservationIgnored private var seekBefore: UInt?

    init(engine: any PlaybackItemHost) { self.engine = engine }

    func reset() {
        (formats, selected, wantedLabel) = ([], nil, "")
        cancel()
    }

    func cancel() {
        request?.cancel()
        request = nil
        isLimited = false
        _ = begin()
        host?.isQualityChangePending = false
    }

    func select(_ format: VideoFormat?) {
        guard let host else { return }
        selected = format
        wantedLabel = format?.qualityLabel ?? ""
        request?.cancel()
        let mine = begin()
        let position = host.currentTime
        let quality = format.flatMap { AppSettings.VideoQuality.from(height: $0.height) } ?? .auto
        request = Task { [weak self] in
            guard let self, owns(mine) else { return }
            await reload(at: position, quality: quality)
        }
    }

    /// Играет всегда главный плейлист: в плейлистах отдельных качеств нет звука.
    func reload(at position: TimeInterval, quality: AppSettings.VideoQuality) async {
        guard let host, let source = host.reloadableSource, !Task.isCancelled else { return }
        let mine = begin()
        let audioOnly = host.streamsAudioOnlyNow
        let proxied = await StreamCacheRouting.startSession(
            source, maxHeight: quality.maxHeight, audioOnly: audioOnly, externalPlayback: host.usesAirPlayRoute
        )
        // Пока прокси запускался, могли выбрать другое или включить AirPlay: приёмнику он недоступен.
        let usable = owns(mine) && !(proxied?.host == loopback && host.usesAirPlayRoute)
        if let proxied, !usable { await HLSCachingProxy.shared.endSession(matching: proxied) }
        guard owns(mine), let address = (usable ? proxied : nil) ?? (source.kind == .files ? nil : source.url) else { return }

        host.noteConfiguredProxy(address, audioOnly: audioOnly)
        let item = makeItem(address, source)
        item.limitQuality(to: quality.maxHeight)
        // Старт после двух секунд запаса, а большой запас набирается уже на ходу.
        item.preferredForwardBufferDuration = 2
        Task { [weak item] in
            try? await Task.sleep(for: .seconds(5))
            item?.preferredForwardBufferDuration = PlaybackBufferPolicy.videoForwardBuffer
        }
        install(item, at: position, quality: quality, attempt: mine)
    }

    /// iPhone не смог декодировать поток: тот же плейлист, но не выше 1080p.
    func reloadLimited(at position: TimeInterval) async {
        guard let source = host?.reloadableSource, source.kind == .hls, !Task.isCancelled else { return }
        isLimited = true
        let mine = begin()
        let item = makeItem(source.url, source)
        item.limitQuality(to: 1080)
        install(item, at: position, quality: .auto, attempt: mine)
    }

    private func makeItem(_ address: URL, _ source: ResolvedStream) -> AVPlayerItem {
        let item = AVPlayerItem(asset: AVURLAsset(
            url: address, options: ["AVURLAssetHTTPHeaderFieldsKey": source.headers]
        ))
        item.audioTimePitchAlgorithm = .spectral
        return item
    }

    private func begin() -> UInt {
        attempt &+= 1
        seekBefore = host?.latestExplicitSeek?.sequence
        waiting?.cancel()
        waiting = nil
        return attempt
    }

    private func owns(_ mine: UInt) -> Bool { !Task.isCancelled && attempt == mine }

    private func install(_ item: AVPlayerItem, at position: TimeInterval,
                         quality: AppSettings.VideoQuality, attempt mine: UInt) {
        guard owns(mine) else { return }
        let old = (engine.player.currentItem?.asset as? AVURLAsset)?.url
        host?.isQualityChangePending = true
        engine.install(item)
        if let old, old.host == loopback, old != (item.asset as? AVURLAsset)?.url {
            Task { await HLSCachingProxy.shared.endSession(matching: old) }
        }
        waiting = Task { [weak self] in
            let status = await PlaybackViewModel.waitForPlaybackItemStatus(item)
            guard let self, owns(mine), engine.player.currentItem === item, let host else { return }
            if status == .readyToPlay {
                // Перемотка могла закончиться на старом элементе, пока собирался новый.
                let seek = host.latestExplicitSeek.flatMap { $0.sequence == self.seekBefore ? nil : $0.target }
                host.qualityDidSwitch(item, at: seek ?? position)
            } else {
                host.isQualityChangePending = false
                let problem = item.error ?? CocoaError(.fileReadUnknown, userInfo: [
                    NSLocalizedDescriptionKey: "Выбранное качество не загрузилось.",
                ])
                log.error("[quality] \(quality.rawValue) не открылось: \((problem as NSError).code)")
                await host.qualityDidFail(problem, quality: quality, wasLimited: isLimited)
            }
        }
    }
}

private let loopback = "127.0.0.1"
