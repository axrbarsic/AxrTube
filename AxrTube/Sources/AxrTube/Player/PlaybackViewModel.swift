import AVFoundation
import AxrTubeCore
import Observation

/// Единственный плеер приложения: что играет, как это показать и чем управлять.
///
/// Здесь только состояние и сборка частей. Поведение разложено по темам в расширениях:
/// открытие ролика, перемотка, качество, AirPlay, боевой режим и так далее.
@MainActor
@Observable
public final class PlaybackViewModel {
    // MARK: Части

    @ObservationIgnored let engine: PlaybackEngine
    @ObservationIgnored let route: RouteController
    let api: InnerTubeAPI
    let sponsorBlock: SponsorBlockService
    let currentQueue: CurrentQueueStore
    let quality: QualitySwitcher
    let sound: AudioTrackModel
    let rating: VideoRating
    let sleepTimer = SleepTimer()
    let sponsors = SponsorSkipper()
    let captionsManager: CaptionsManager
    var tracker: WatchtimeTracker
    @ObservationIgnored var library = PinnedStreamLibrary.shared
    @ObservationIgnored lazy var sourceResolver = SourceResolver(api: api)
    #if canImport(UIKit)
    @ObservationIgnored let nowPlaying = NowPlayingController()
    @ObservationIgnored let remoteCommands = RemoteCommands()
    #endif
    #if os(iOS)
    public let russianTranscriptTranslation: RussianTranscriptTranslationService
    #endif

    public var player: AVPlayer { engine.player }
    /// Работа над текущим выбором ролика.
    var session: PlaybackSession { engine.session }

    // MARK: Что играет

    var currentVideo: Video?
    /// Просмотренное за этот запуск, от старого к новому.
    var history: [Video] = []
    public internal(set) var playerInfo: PlayerInfo?
    public internal(set) var relatedVideos: [Video] = []
    public internal(set) var chapters: [Chapter] = []
    public internal(set) var endCards: [EndCard] = []
    public internal(set) var hasPrevious = false
    public internal(set) var hasNext = false
    /// Источник в плеере; `nil` у скачанных и сохранённых роликов.
    @ObservationIgnored var playingSource: ResolvedStream?
    @ObservationIgnored var sourceAttempts = StreamAttempts()
    /// «Стоп» оставляет элемент в плеере: тот же ролик откроется мгновенно.
    var parkedVideoId: String?
    /// Лента повторяет ролик по кругу независимо от настройки повтора.
    public var loopsCurrentItem = false

    // MARK: Как играет

    public var isLoading: Bool { engine.state.isPreparing }
    public var isPlaying: Bool { engine.state.isPlaying }
    public var error: Error? { engine.state.error }
    public internal(set) var videoEnded = false
    public internal(set) var currentTime: TimeInterval = 0
    public internal(set) var duration: TimeInterval = 0
    public internal(set) var isScrubbing = false
    public internal(set) var scrubTime: TimeInterval = 0
    public internal(set) var isHoldingToSpeed = false
    public internal(set) var isAirPlaying = false
    /// Экран приложения. Блокировка телефона — это не прерывание звука.
    public internal(set) var playbackSceneState = PlaybackSceneState.active
    /// Новый элемент ставится вместо играющего: часам плеера пока верить нельзя.
    var isQualityChangePending = false

    // MARK: Что показать

    public var settings: AppSettings
    /// Сохраняет выбор, сделанный в плеере. Без него выбор забылся бы при следующей смене настроек.
    @ObservationIgnored var saveSettings: ((_ change: (inout AppSettings) -> Void) -> Void)?
    public var toastMessage: String?
    /// Пояснение под крутилкой, если открытие затянулось.
    public internal(set) var retryStatusMessage: String?
    public var controlsVisible = false
    public var isLandscape = false
    public internal(set) var statsForNerdsVisible = false
    public internal(set) var stats: [PlaybackStat] = []
    @ObservationIgnored var startup = StartupReport()
    @ObservationIgnored var controlsTimer: Task<Void, Never>?

    // MARK: Только звук

    /// Режим элемента, который стоит в плеере сейчас.
    public internal(set) var isAudioOnlyMode = false
    /// Режим, который просили; элемент может ещё готовиться.
    var requestedAudioOnlyMode = false
    /// Картинку этого ролика попросили, несмотря на экономию трафика.
    @ObservationIgnored var videoRequestedFor: String?
    /// Этот ролик просили только слушать.
    @ObservationIgnored var audioForcedFor: String?
    @ObservationIgnored var installedProxyMode: (path: String, audioOnly: Bool)?
    @ObservationIgnored var modeRebuildID: UUID?
    @ObservationIgnored var modeResumePosition: TimeInterval?
    @ObservationIgnored var streamTransitionTask: Task<Void, Never>?
    @ObservationIgnored var mobilePath = MobilePathSettler()

    // MARK: Кэш потока

    /// Адрес, с которого прокси берёт текущий поток.
    @ObservationIgnored var streamCacheDirectSource: (url: URL, headers: [String: String])?
    var cachedTimeRanges: [ClosedRange<Double>] = []
    var isFullyCached = false
    /// Запас самого AVPlayer: показывается, когда кэш не используется.
    var bufferedTimeRanges: [ClosedRange<Double>] = []
    @ObservationIgnored var cacheProgressTask: Task<Void, Never>?
    @ObservationIgnored var bufferSampleTask: Task<Void, Never>?

    // MARK: Боевой режим

    @ObservationIgnored let combatRecovery = CombatRecoveryState()
    @ObservationIgnored let promises = PlaybackPromises()
    @ObservationIgnored var combatHeadTask: Task<Void, Never>?
    @ObservationIgnored var upNextPrefetchedFor: String?

    // MARK: Перемотка

    /// Куда перематываем; часы плеера узнают об этом позже.
    var pendingSeekTarget: TimeInterval?
    @ObservationIgnored var seekSequence: UInt = 0
    @ObservationIgnored var latestExplicitSeek: (sequence: UInt, target: TimeInterval)?
    @ObservationIgnored nonisolated(unsafe) var playbackSeekDeadlineTask: Task<Void, Never>?
    /// Место, с которого начать, когда элемент будет готов.
    var savedPositionToRestore: TimeInterval?

    // MARK: AirPlay

    @ObservationIgnored var airPlaySeekOwner: AirPlaySeekOwner?
    @ObservationIgnored var airPlayVODTimeline = AirPlayVODTimeline()
    @ObservationIgnored var airPlayReturnCoordinator = AirPlayReturnCoordinator()
    @ObservationIgnored var returnFromExternalVideoID: String?
    @ObservationIgnored nonisolated(unsafe) var airPlayResumePositionTask: Task<Void, Never>?

    // MARK: Наблюдение за элементом

    @ObservationIgnored nonisolated(unsafe) var timeObserver: Any?
    @ObservationIgnored nonisolated(unsafe) var playerObservations: [NSKeyValueObservation] = []
    @ObservationIgnored var itemObserverTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) var itemLifecycleTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) var durationObserverTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) var playbackProgressTask: Task<Void, Never>?
    @ObservationIgnored weak var playbackProgressItem: AVPlayerItem?
    @ObservationIgnored var playbackProgressIntent: UInt?
    /// Вставки, которые в боевом режиме не скачиваются.
    @ObservationIgnored var skippedParts = SkippedParts.none
    /// Реестр держит источник амплитуды слабой ссылкой.
    @ObservationIgnored var streamAudioScope: StreamAudioScope?
    @ObservationIgnored var audioScopeInstallationTask: Task<Void, Never>?
    @ObservationIgnored var audioScopeItemObservation: NSKeyValueObservation?
    /// Засчитывается только то, что сыграл этот элемент в этой сессии.
    @ObservationIgnored var watchedVideoID: String?
    @ObservationIgnored weak var watchedPlayerItem: AVPlayerItem?
    @ObservationIgnored var watchedGeneration: UInt?

    // MARK: Восстановление

    @ObservationIgnored var navigationTask: Task<Void, Never>?
    @ObservationIgnored var sourceSearchTask: Task<Void, Never>?
    @ObservationIgnored var sourceSearchID: UUID?
    @ObservationIgnored var stallRecoveryTask: Task<Void, Never>?
    @ObservationIgnored weak var stallRecoveryItem: AVPlayerItem?
    @ObservationIgnored var stallRecoveryID: UUID?
    @ObservationIgnored nonisolated(unsafe) var localTransportRepairTask: Task<Void, Never>?
    @ObservationIgnored var localTransportRepairUsed = false
    @ObservationIgnored var localTransportRepairTarget: (position: TimeInterval, sequence: UInt)?

    // MARK: Вход

    var hasAuthToken = false
    @ObservationIgnored var authSnapshotGeneration: UInt64?
    @ObservationIgnored var authPropagationTask: Task<Void, Never>?

    // MARK: - Сборка

    public convenience init(api: InnerTubeAPI = InnerTubeAPI(), settings: AppSettings = AppSettings(),
                            currentQueue: CurrentQueueStore = .shared) {
        #if canImport(UIKit)
        self.init(api: api, settings: settings, currentQueue: currentQueue, audio: DeviceAudioSystem())
        #else
        self.init(api: api, settings: settings, currentQueue: currentQueue, audio: DesktopAudioSystem())
        #endif
    }

    init(api: InnerTubeAPI = InnerTubeAPI(), sponsorBlock: SponsorBlockService = SponsorBlockService(),
         settings: AppSettings = AppSettings(), currentQueue: CurrentQueueStore = .shared, audio: any AudioSystem) {
        let engine = PlaybackEngine()
        (self.api, self.sponsorBlock, self.settings, self.currentQueue) = (api, sponsorBlock, settings, currentQueue)
        self.engine = engine
        route = RouteController(audio: audio, engine: engine)
        quality = QualitySwitcher(engine: engine)
        sound = AudioTrackModel(player: engine.player)
        rating = VideoRating(api: api)
        tracker = WatchtimeTracker(api: api)
        #if os(iOS)
        let translation = RussianTranscriptTranslationService()
        let books = TranscriptBookService()
        russianTranscriptTranslation = translation
        captionsManager = CaptionsManager(
            russianTranscriptLoader: { try await translation.translate(request: $0, progress: $1) },
            russianTranscriptPriorityUpdater: { translation.updatePriority(playbackTime: $0) },
            transcriptBookLoader: { try await books.prepare($0) }
        )
        #else
        captionsManager = CaptionsManager()
        #endif

        player.allowsExternalPlayback = true
        // Картинка в ленте живёт без системного плеера: без этого звук замолчал бы при блокировке.
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        engine.onChange = { [weak self] in self?.playbackStateChanged(from: $0, to: $1) }
        quality.host = self
        sponsors.host = self
        sponsors.player = player
        route.host = self
        // Только настройка: запуск приложения не должен прерывать чужую музыку.
        _ = route.audio.configure(reason: "player initialization")
        startObservingPlayer()
        setupRemoteCommandCenter()
    }

    deinit {
        if let timeObserver { engine.player.removeTimeObserver(timeObserver) }
        for observation in playerObservations { observation.invalidate() }
        for task in [itemLifecycleTask, durationObserverTask, playbackProgressTask, localTransportRepairTask,
                     playbackSeekDeadlineTask, airPlayResumePositionTask] { task?.cancel() }
        audioScopeInstallationTask?.cancel()
        audioScopeItemObservation?.invalidate()
    }
}

extension PlaybackViewModel: SponsorSkipHost {
    public func snapCurrentTime(to seconds: Double) { currentTime = seconds }
}
