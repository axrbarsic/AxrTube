import Foundation

/// Настройки приложения. Чтобы добавить новую, нужны две строки: свойство со
/// значением по умолчанию здесь и запись в таблице `AppSettings+Storage`.
public struct AppSettings: Sendable {
    // Воспроизведение
    public var preferredQuality = VideoQuality.auto
    public var playbackSpeed = 1.0
    public var videoGravityMode = VideoGravityMode.fit
    public var autoplayEnabled = true
    public var loopEnabled = false
    public var shuffleEnabled = false
    public var queueShuffleEnabled = false
    public var prefetchUpNextEnabled = false

    // Плеер и окна
    public var backgroundPlaybackEnabled = true
    public var pipEnabled = true
    public var miniPlayerEnabled = true
    public var landscapeAlwaysPlay = false
    /// Плеер всегда перематывает на 10 секунд; поля хранятся ради старых записей.
    public var seekBackSeconds = 10
    public var seekForwardSeconds = 30
    /// Через сколько секунд прячутся кнопки плеера.
    public var controlsHideTimeout = 4

    // Звук и субтитры. `nil`: дорожку выбирает YouTube, субтитры выключены.
    public var preferredAudioLanguage: String?
    public var preferredCaptionLanguage: String?
    public var subtitlesLanguage: String?
    public var airPlayMixesWithOtherAudio = false
    public var oscilloscopeEnabled = false
    public var scopeStyle = ScopeStyle.fog

    // Трафик
    public var dataSaver = DataSaverMode.cellular
    public var combatMode = false
    /// Бегущая стенограмма под плеером боевого режима.
    public var spokenTranscript = true
    public var transcriptStyle = TranscriptStyle.sheet
    public var audioOnlyMode = false
    public var lowBandwidthAudioMode = false

    // Сохранённое
    public var watchLaterAutoDownload = true
    public var deleteSavedAfterWatching = false
    /// Заранее качать звук новинок подписок, пока сеть бесплатная.
    public var newsAutoDownload = true
    /// Канал → его название: новинки этих каналов сами не качаются.
    public var newsSkippedChannels: [String: String] = [:]
    public var offlineAutoSaveMode = OfflineAutoSaveMode.off
    /// При нехватке места новое сохранение отменяется, старые ролики не удаляются.
    public var offlineStorageLimitMB = 4096
    public var downloadsWiFiOnly = false

    // Ленты
    public var hideShorts = false
    public var hideLiveShorts = false
    public var hideVideoPremieres = false
    public var showMovies = false
    public var hideWatched = false
    /// Мелкие обложки за текстом карточек боевого режима.
    public var combatCovers = true
    /// Обложки в «Матрице» зелёные; иначе в своих цветах.
    public var greenCovers = true
    public var historyState = HistoryState.enabled
    /// Канал → его название: оно нужно списку в настройках.
    public var blockedChannels: [String: String] = [:]

    // Внешний вид
    public var appearance = Appearance.system
    public var themeName = ThemeName.matrix
    public var compactThumbnails = false
    public var compactSearchCards = false
    public var compactMediaLibraryCards = false
    public var experimentalEDRPressGlowEnabled = true
    public var dynamicIslandMode = PlaybackLiveActivityMode.off

    // Вставки в роликах
    public var sponsorBlockEnabled = true
    public var sponsorBlockActions = Self.defaultSponsorActions
    /// Более короткие отрезки не трогаем.
    public var sponsorBlockMinSegmentDuration = 0.0
    public var sponsorBlockExcludedChannels: [String: String] = [:]

    /// Растёт, когда старые настройки надо один раз исправить.
    public var settingsVersion = 6

    public init() {}

    public static let availableSpeeds = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
}

public extension AppSettings {
    /// Боевой режим прячет Shorts, но выбор пользователя не меняет.
    var showShorts: Bool {
        get { !hideShorts && !combatMode }
        set { hideShorts = !newValue }
    }

    func sponsorAction(for category: SponsorSegment.Category) -> SponsorBlockAction {
        sponsorBlockActions[category] ?? .nothing
    }

    /// Отрезки, о которых стоит спрашивать сервис.
    var activeSponsorCategories: Set<SponsorSegment.Category> {
        Set(SponsorSegment.Category.allCases.filter { sponsorAction(for: $0) != .nothing })
    }

    private static var defaultSponsorActions: [SponsorSegment.Category: SponsorBlockAction] {
        Dictionary(uniqueKeysWithValues: SponsorSegment.Category.allCases.map { category in
            switch category {
            case .sponsor, .selfPromo: (category, .skip)
            case .interaction, .intro, .preview, .musicOfftopic: (category, .showToast)
            case .outro, .filler, .poiHighlight: (category, .nothing)
            }
        })
    }
}
