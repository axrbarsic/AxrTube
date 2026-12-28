#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore

/// Плеер для экранов на Flutter: движок, кэш, маршрут звука и кнопки блокировки те же, что в приложении на Swift.
/// Что открыть и что играть следующим, решают экраны.
@MainActor
public final class EmbeddedPlayer {
    let engine = PlaybackEngine()
    let route: RouteController
    let nowPlaying = NowPlayingController()
    let tracks: AudioTrackModel
    let screen: EmbeddedScreen
    private let remote = RemoteCommands()
    private let hosts = NSHashTable<AnyObject>.weakObjects()
    /// Пока играет он, кнопки на клавиатуре и наушниках слушается он.
    public weak var standIn: (any EmbeddedStandIn)?

    /// Свежие сведения для экранов.
    public var onReport: (([String: Any]) -> Void)?
    /// На блокировке или наушниках нажали «следующий» (`true`) либо «прошлый».
    public var onTurn: ((Bool) -> Void)?

    var source: EmbeddedSource?
    var maxHeight: Int?
    var language: String?
    var speed: Float = 1
    var isEnded = false
    var isStalled = false
    var problem: String?
    var heights: [Int] = []
    var cached: StreamCacheProgress?
    var scope: StreamAudioScope?
    var lastReport: NSDictionary?
    var observations: [NSKeyValueObservation] = []
    var clock: Task<Void, Never>?
    var progress: Task<Void, Never>?
    /// С какого времени плеер ждёт данных.
    var waitingSince: Date?
    /// Докуда было загружено, когда смотрели прошлый раз.
    var loadedEnd: TimeInterval = 0
    /// Когда плеер последний раз сам подключался заново.
    var revived = Date.distantPast
    /// Место, с которого откроется ещё не готовый ролик, и заиграет ли он сразу.
    var opening: TimeInterval?
    var opensPlaying = false
    /// Не даёт уснуть, пока звук молчит не по воле человека.
    let hold: SilenceHold
    var breathed: LastBreath?
    var farewell: (any NSObjectProtocol)?

    /// Телевизор или колонка. Остальное про них в `EmbeddedPlayer+Receiver`.
    var receiver = ReceiverPlan()
    var returnsToPhone = false
    /// Объявлены в сети, но не отвечают.
    var silent: [String] = []
    var checking: Task<[String], Never>?
    var settling: Task<Void, Never>?
    var watching: Task<Void, Never>?
    var losing: Task<Void, Never>?

    var player: AVPlayer { engine.player }

    public init() {
        let audio = Self.audio()
        route = RouteController(audio: audio, engine: engine)
        hold = SilenceHold(audio)
        tracks = AudioTrackModel(player: engine.player)
        screen = EmbeddedScreen(player: engine.player)
        route.host = self
        route.audio.startObserving()
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        observePlayer()
        watchReturn()
        // Прошлый запуск читаем раньше, чем новый ролик запишет своё.
        _ = Self.lastFall
        watchFarewell()
        remote.install { [weak self] in self?.obey($0) }
    }

    private static func audio() -> any AudioSystem {
        #if os(iOS)
        DeviceAudioSystem()
        #else
        DesktopAudioSystem()
        #endif
    }

    /// Имя телевизора или колонки; Mac его не сообщает.
    static var receiverName: String {
        #if os(iOS)
        DeviceAudioSystem.receiverName ?? ""
        #else
        ""
        #endif
    }

    public var videoID: String? { source?.id }
    public var time: TimeInterval {
        if let opening { return opening }
        let now = player.currentTime().seconds
        return now.isFinite ? now : 0
    }
    var duration: TimeInterval {
        let known = player.currentItem?.duration.seconds ?? 0
        // У файлов YouTube длина в заголовке бывает вдвое больше настоящей.
        if let told = source?.duration, told > 0, !known.isFinite || known <= 0 || known > told + 2 { return told }
        return known.isFinite ? known : 0
    }

    // MARK: - Команды

    public func open(_ source: EmbeddedSource) {
        if source.id != self.source?.id { TrafficMeter.shared.startVideo() }
        self.source = source
        (isEnded, isStalled, problem, heights, cached) = (false, false, nil, [], nil)
        tracks.reset()
        returnsToPhone = false
        receiver.opened(now: ProcessInfo.processInfo.systemUptime, at: source.start)
        load(source, at: source.start, plays: true)
    }

    public func toggle() {
        if player.timeControlStatus != .paused || engine.state.isPlaying { return pause("toggle") }
        play("toggle")
    }

    public func play(_ reason: String) {
        if isEnded { seek(to: 0) }
        guard player.currentItem?.status != .failed else {
            if let source { problem = nil; load(source, at: time, plays: true) }
            return
        }
        route.userPlay(reason: reason)
        report()
    }

    public func pause(_ reason: String) {
        route.userPause(reason: reason)
        refreshLockScreen()
        report()
    }

    public func stop() {
        let old = (player.currentItem?.asset as? AVURLAsset)?.url
        engine.beginSession()
        route.cancelPendingWork()
        engine.stop()
        engine.install(nil)
        if let old { Task { await HLSCachingProxy.shared.endSession(matching: old) } }
        (source, scope, cached, opening) = (nil, nil, nil, nil)
        nowPlaying.clear()
        route.audio.deactivate(reason: "player stop")
        report()
    }

    public func seek(to place: TimeInterval) {
        isEnded = false
        receiver.sought(to: place)
        if opening != nil { opening = place; return }
        let target = CMTime(seconds: max(0, place), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.refreshLockScreen(); self?.report() }
        }
    }

    public func setSpeed(_ speed: Double) {
        self.speed = Float(speed)
        player.defaultRate = self.speed
        if player.rate > 0 { player.rate = self.speed }
        refreshLockScreen()
    }

    /// Прокси отдаёт плееру одно качество, поэтому новое открывается заново с того же места.
    public func setQuality(_ height: Int?) {
        guard height != maxHeight else { return }
        maxHeight = height
        guard let source, source.isHLS, player.currentItem != nil else { return }
        load(source, at: time, plays: engine.state.isPlaying)
    }

    public func setSound(_ language: String?) {
        guard language != self.language else { return }
        self.language = language
        if let item = player.currentItem { tracks.read(from: item, wanted: language) }
    }

    private func obey(_ command: RemoteCommand) {
        if let standIn { return obey(command, standIn) }
        switch command {
        case .play: play("remote")
        case .pause: route.remotePause(reason: "remote"); refreshLockScreen()
        case .toggle: toggle()
        case .next: onTurn?(true)
        case .previous: onTurn?(false)
        case .skip(let step): seek(to: duration > 0 ? min(time + step, duration) : time + step)
        case .seek(let place): seek(to: place)
        }
    }

    // MARK: - Кто следит за сменой ролика

    #if os(iOS)
    func add(_ effect: EmbeddedEffect) { hosts.add(effect) }

    func tellEffects() {
        for case let effect as EmbeddedEffect in hosts.allObjects { effect.refresh() }
    }
    #else
    /// Живых эффектов на Mac нет.
    func tellEffects() {}
    #endif
}
#endif
