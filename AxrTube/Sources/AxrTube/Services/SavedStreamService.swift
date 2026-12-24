import Foundation
import Observation
import AxrTubeCore

/// Keeps an on-device library independently from the active account's remote
/// Watch Later list. Network work is bound to a single auth generation.
@MainActor
@Observable
final class SavedStreamService {
    static let shared = SavedStreamService()

    private let remoteState: SavedWatchLaterState
    var watchLater: [Video] { remoteState.videos }
    var isSyncing: Bool { remoteState.loading }
    var syncError: Error? { remoteState.error }
    var hasMoreWatchLater: Bool { remoteState.hasMore }

    /// Итог действия из меню карточки: показывает корневой экран.
    var notice: String? {
        didSet { if let notice { Self.log.notice("[сообщение] \(notice)") } }
    }
    private static let log = AppLog(category: "Downloads")

    private let library: PinnedStreamLibrary
    private let completer: PinnedStreamCompleter
    private let defaults: UserDefaults
    private var configured = false
    private var networkWatch: Task<Void, Never>?
    private var settings: () -> AppSettings = { AppSettings() }
    private let coverage: SavedWatchedCoverage
    private let warnings: DownloadWarnings
    private var spaceWatch: Task<Void, Never>?
    private let clock: () -> Double
    private var activePlaybackID: String?
    private var autoDeleteEpoch: UInt = 0
    private var pendingAutoDelete: [String: Date] = [:]
    private var excludedFromAutoDownload: Set<String>
    private var localWork: [String: (id: UUID, task: Task<Void, Never>)] = [:]

    private static let exclusionsKey = "axr.savedStreams.explicitlyRemoved"
    static let autoDownloadLimit = 8

    init(library: PinnedStreamLibrary = .shared, completer: PinnedStreamCompleter = .shared,
         defaults: UserDefaults = .standard, settings: @escaping () -> AppSettings = { AppSettings() },
         clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime },
         remoteState: SavedWatchLaterState = SavedWatchLaterState()) {
        self.library = library
        self.completer = completer
        self.defaults = defaults
        self.settings = settings
        self.clock = clock
        self.remoteState = remoteState
        coverage = SavedWatchedCoverage(defaults: defaults)
        warnings = DownloadWarnings(defaults: defaults)
        excludedFromAutoDownload = Set(defaults.stringArray(forKey: Self.exclusionsKey) ?? [])
    }

    func start(api: InnerTubeAPI, settings: @escaping () -> AppSettings, auth: @escaping () -> AuthSessionSnapshot) {
        self.settings = settings
        remoteState.remote = api
        remoteState.auth = auth
        authenticationChanged()
        if !configured {
            configured = true
            networkChanged()
            networkWatch = Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: NetworkPathObserver.didChange).map({ _ in () }) {
                    self?.networkChanged()
                }
            }
            spaceWatch = Task { [weak self, library] in
                for await _ in NotificationCenter.default.notifications(named: StreamSegmentCache.ranOutOfSpace).map({ _ in () }) {
                    if let missing = await library.cache.missingSpace() { self?.warn(.space(missing: missing)) }
                }
            }
            Task { [weak self, completer, library] in
                await completer.setResolver { videoID in
                    guard let info = try? await api.fetchStartupPlayerInfo(videoId: videoID),
                          let hls = info.hlsURL else { return nil }
                    return StreamSource(master: hls, headers: [
                        "User-Agent": ClientProfile.web.userAgent,
                        "Origin": "https://www.youtube.com",
                        "Referer": "https://www.youtube.com/",
                    ], fileMaster: DirectFileHLS.master(formats: info.formats))
                }
                await completer.setLightResolver { [weak self] videoID, needsFiles in
                    let preferred = await self?.preferredAudioLanguage
                    let isNews = await self?.isNewsDownload(videoID) == true
                    let found = try await CombatResolution.resolve(api: api, videoID: videoID, preferred: preferred,
                                                                   needsFiles: needsFiles, asAccount: !isNews)
                    // Вместе со звуком на телефон ложится и текст: он в сто раз легче.
                    _ = await CaptionShelf.shared.keep(videoID, from: found.info.captionTracks)
                    return found.tracks.map(\.track)
                }
                await completer.setActivityHandler { [weak self] now in
                    await DownloadActivity.shared.set(now)
                    if now.failing > 0 { await self?.warn(.failing(now.failing)) }
                }
                await library.validateCompleted()
                self?.resume()
                await self?.nameRecovered(api: api)
            }
        } else {
            resume()
            Task { await syncWatchLater() }
        }
    }

    /// Говорит о помехе сам, но об одной и той же не чаще положенного.
    func warn(_ warning: DownloadWarning) {
        if warnings.shouldShow(warning) { notice = warning.text }
    }

    /// Wi-Fi появился: очередь продолжается сразу.
    private func networkChanged() {
        DownloadActivity.shared.set(isOnline: NetworkPathObserver.shared.isAvailable, wifi: NetworkPathObserver.shared.wifi)
        resume()
    }

    /// У файлов, потерянных прежней версией, не сохранилось названий.
    private func nameRecovered(api: InnerTubeAPI) async {
        for id in library.untitled where settings().policy.allows(.enrichment) {
            guard let video = try? await api.fetchStartupPlayerInfo(videoId: id).video else { continue }
            library.describe(id, title: video.title, channelTitle: video.channelTitle)
        }
    }

    func authenticationChanged() {
        let snapshot = remoteState.auth()
        guard remoteState.activate(snapshot) else { return }
        if snapshot.isSignedIn { Task { await syncWatchLater() } }
    }

    private var allowsDownloads: Bool { settings().policy.allows(.download) }

    func reconcileTrafficMode() async {
        if !allowsDownloads { await completer.suspendTransfers() }
        resume()
    }

    /// В боевом режиме докачивается только звук, о котором попросили.
    private var pendingNow: [String] {
        library.pendingInOrder(onlyLight: !allowsDownloads, hasFreeWiFi: NetworkPathObserver.shared.wifi == .free)
    }

    var playingID: String? { activePlaybackID }

    func resume() {
        guard configured, !pendingNow.isEmpty else { return }
        Task { [weak self, library, completer] in
            await completer.startVerified(
                pending: { @MainActor [weak self] in self?.pendingNow ?? [] },
                allowsMobileVideo: { @MainActor [weak self] in
                    guard let self else { return false }
                    return !self.settings().downloadsWiFiOnly
                },
                report: { id, pin, progress, complete in
                    await library.update(id, progress: progress, isComplete: complete, expectedPin: pin)
                }
            )
        }
    }

    private var preferredAudioLanguage: String? { settings().preferredAudioLanguage }

    /// Сохранён по просьбе. Скачанная сама новинка сохранённой не считается.
    func isSaved(_ videoID: String) -> Bool { library.entry(videoID).map { !$0.isFromNews } ?? false }
    func isNewsDownload(_ videoID: String) -> Bool { library.entry(videoID)?.isFromNews == true }

    /// Новинка подписок: лёгкий звук, без вопросов и уведомлений.
    func keepNews(_ video: Video) async {
        let id = video.id
        guard library.entry(id) == nil, localWork[id] == nil, !excludedFromAutoDownload.contains(id) else { return }
        enqueueLocal(id) { eligible in
            await self.library.pin(video, progress: 0, isComplete: false, light: true, fromNews: true,
                                   whileAuthorized: { eligible() && !self.excludedFromAutoDownload.contains(id) })
        }
        await waitForLocalOperation(id)
    }

    /// Explicit Save keeps the video on this phone and adds it to Watch Later.
    func save(_ video: Video, audioOnly: Bool, onResult: ((LocalSaveResult) -> Void)? = nil) {
        let snapshot = remoteState.auth()
        remoteState.activate(snapshot)
        setExcluded(video.id, false)
        keepOnPhone(video, audioOnly: audioOnly) { [weak self] result in
            if let self, result.accepted, remoteState.isCurrent(snapshot) {
                remoteState.request(video.id, video: video)
            }
            onResult?(result)
        }
    }

    /// Весь звук самой лёгкой дорожкой, без воспроизведения и без изменений в аккаунте.
    func downloadLightAudio(_ video: Video, onResult: ((LocalSaveResult) -> Void)? = nil) {
        setExcluded(video.id, false)
        keepOnPhone(video, audioOnly: true, light: true, onResult: onResult)
    }

    /// The download action on a remote-only row has no remote side effect.
    func download(_ video: Video, onResult: ((LocalSaveResult) -> Void)? = nil) {
        setExcluded(video.id, false)
        keepOnPhone(video, audioOnly: wantsAudioOnlyDownload, onResult: onResult)
    }

    private func keepOnPhone(_ video: Video, audioOnly: Bool, light: Bool = false, onResult: ((LocalSaveResult) -> Void)?) {
        let id = video.id
        pendingAutoDelete[id] = nil // an explicit re-save must survive old cleanup
        enqueueLocal(id) { eligible in
            let authorized = { @MainActor in eligible() && !self.excludedFromAutoDownload.contains(id) }
            guard authorized() else { onResult?(.superseded); return }
            if self.library.entry(id) == nil {
                await self.library.pin(video, progress: 0, isComplete: false, audioOnly: audioOnly, light: light,
                                       whileAuthorized: authorized)
            } else if self.isNewsDownload(id) {
                await self.library.adopt(id, audioOnly: audioOnly, light: light)
            } else if light, self.library.entry(id)?.isComplete == false, self.library.entry(id)?.isLightAudio == false {
                await self.library.makeLight(id)
            }
            guard authorized() else { onResult?(.superseded); return }
            guard let entry = self.library.entry(id) else {
                onResult?(await self.library.cache.missingSpace().map { .noSpace(missing: $0) } ?? .failed)
                return
            }
            if entry.isComplete { onResult?(.ready(audioOnly: entry.isAudioOnly)) }
            else { self.resume(); onResult?(.queued(audioOnly: entry.isAudioOnly)) }
        }
    }

    /// Only an explicit combined-list removal changes Watch Later. Whether a
    /// video exists on a later page must not be guessed from currently shown rows.
    func remove(_ videoID: String) {
        removeLocal(videoID)
        remoteState.request(videoID, video: nil)
    }

    func removeLocal(_ videoID: String) {
        setExcluded(videoID, true)
        pendingAutoDelete[videoID] = nil
        coverage.forget(videoID)
        enqueueLocal(videoID) { current in
            _ = await self.library.remove(videoID, whileAuthorized: current)
        }
    }

    private typealias CurrentOperation = @MainActor () -> Bool
    private func enqueueLocal(_ id: String, work: @escaping @MainActor (@escaping CurrentOperation) async -> Void) {
        let prior = localWork[id]?.task, operation = UUID()
        let task = Task { @MainActor in
            await prior?.value
            await work { self.localWork[id]?.id == operation }
            if self.localWork[id]?.id == operation { self.localWork[id] = nil }
        }
        localWork[id] = (operation, task)
    }

    func waitForLocalOperation(_ id: String) async { await localWork[id]?.task.value }

    private func setExcluded(_ videoID: String, _ excluded: Bool) {
        if excluded { excludedFromAutoDownload.insert(videoID) }
        else { excludedFromAutoDownload.remove(videoID) }
        defaults.set(excludedFromAutoDownload.sorted(), forKey: Self.exclusionsKey)
    }

    var wantsAudioOnlyDownload: Bool {
        let s = settings()
        return DataSaverPolicy.streamsAudioOnly(mode: s.dataSaver, audioOnlySetting: s.audioOnlyMode,
                                                onMobileNetwork: NetworkPathObserver.shared.isMobile, videoRequested: false)
    }

    func playbackProgress(videoID: String, time: Double, duration: Double, rate: Double, transport: UInt, isPlaying: Bool) {
        if !settings().deleteSavedAfterWatching, !pendingAutoDelete.isEmpty { autoDeleteDisabled() }
        guard activePlaybackID == videoID, let entry = library.entry(videoID) else { return }
        if coverage.sample(id: videoID, pin: entry.pinnedAt, time: time, duration: duration, rate: rate,
                           transport: transport, playing: isPlaying, clock: clock()) {
            library.markWatched(videoID)
            if settings().deleteSavedAfterWatching { pendingAutoDelete[videoID] = entry.pinnedAt }
        }
    }

    func playbackDiscontinuity(videoID: String?) {
        if videoID == activePlaybackID { coverage.interrupt() }
    }

    func autoDeleteDisabled() {
        autoDeleteEpoch &+= 1
        pendingAutoDelete.removeAll()
    }

    func playbackMoved(from oldID: String?, to newID: String?) {
        guard oldID != newID else { return }
        let former = activePlaybackID
        activePlaybackID = newID
        coverage.leave()
        guard let id = oldID, id == former, let pin = pendingAutoDelete.removeValue(forKey: id),
              settings().deleteSavedAfterWatching else { return }
        let epoch = autoDeleteEpoch
        enqueueLocal(id) { current in
            let allowed = { @MainActor in
                current() && self.autoDeleteEpoch == epoch && self.activePlaybackID != id
                    && self.settings().deleteSavedAfterWatching
            }
            if await self.library.remove(id, expectedPin: pin, whileAuthorized: allowed), current() {
                self.setExcluded(id, true)
                self.coverage.forget(id)
            }
        }
    }

    func syncWatchLater(force: Bool = false) async {
        let snapshot = remoteState.auth()
        await remoteState.sync(force: force)
        await autoPinFirstRows(snapshot)
    }

    func retryWatchLater() async {
        let snapshot = remoteState.auth()
        await remoteState.retry()
        await autoPinFirstRows(snapshot)
    }

    func loadMoreWatchLater() async { await remoteState.loadMore() }

    /// Paging metadata never starts bulk media downloads. Only the first eight
    /// confirmed entries are eligible, matching the existing opt-in policy.
    private func autoPinFirstRows(_ snapshot: AuthSessionSnapshot) async {
        guard allowsDownloads else { return }
        guard settings().watchLaterAutoDownload, remoteState.isCurrent(snapshot), !Task.isCancelled else { return }
        let audioOnly = wantsAudioOnlyDownload
        for video in watchLater.prefix(Self.autoDownloadLimit) {
            let eligible = { @MainActor in
                self.remoteState.isCurrent(snapshot) && !Task.isCancelled && self.settings().watchLaterAutoDownload
                    && !self.excludedFromAutoDownload.contains(video.id) && self.localWork[video.id] == nil
            }
            guard remoteState.isCurrent(snapshot), !Task.isCancelled else { return }
            guard eligible(), library.entry(video.id) == nil else { continue }
            await library.pin(video, progress: 0, isComplete: false, audioOnly: audioOnly, whileAuthorized: eligible)
        }
        resume()
    }
}
