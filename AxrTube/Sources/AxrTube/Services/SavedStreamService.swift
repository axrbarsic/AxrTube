import Foundation
import Observation
import AxrTubeCore

/// Keeps an on-device library independently from the active account's remote
/// Watch Later list. Network work is bound to a single auth generation.
@MainActor
@Observable
final class SavedStreamService {
    static let shared = SavedStreamService()

    enum LocalSaveResult: Equatable {
        case ready(audioOnly: Bool), queued(audioOnly: Bool), failed, superseded

        var message: String? {
            switch self {
            case .ready(audioOnly: true): "Звук сохранён и доступен без интернета"
            case .ready(audioOnly: false): "Видео сохранено и доступно без интернета"
            case .queued(audioOnly: true): "Сохранение звука в очереди"
            case .queued(audioOnly: false): "Сохранение видео в очереди"
            case .failed: "Не удалось начать сохранение"
            case .superseded: nil
            }
        }

        fileprivate var accepted: Bool {
            switch self {
            case .ready, .queued: true
            case .failed, .superseded: false
            }
        }
    }

    private let remoteState: SavedWatchLaterState
    var watchLater: [Video] { remoteState.videos }
    var isSyncing: Bool { remoteState.loading }
    var syncError: Error? { remoteState.error }
    var hasMoreWatchLater: Bool { remoteState.hasMore }

    /// Итог действия из меню карточки: показывает корневой экран.
    var notice: String?

    private let library: PinnedStreamLibrary
    private let completer: PinnedStreamCompleter
    private let defaults: UserDefaults
    private var configured = false
    private var settings: () -> AppSettings = { AppSettings() }
    private let coverage: SavedWatchedCoverage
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
        excludedFromAutoDownload = Set(defaults.stringArray(forKey: Self.exclusionsKey) ?? [])
    }

    func start(api: InnerTubeAPI, settings: @escaping () -> AppSettings, auth: @escaping () -> AuthSessionSnapshot) {
        self.settings = settings
        remoteState.remote = api
        remoteState.auth = auth
        authenticationChanged()
        if !configured {
            configured = true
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
                await library.validateCompleted()
                self?.resume()
                await self?.nameRecovered(api: api)
            }
        } else {
            resume()
            Task { await syncWatchLater() }
        }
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
        if allowsDownloads { resume() }
    }

    func resume() {
        guard configured, allowsDownloads, !library.pending.isEmpty else { return }
        Task { [weak self, library, completer] in
            guard self?.allowsDownloads == true else { return }
            await completer.startVerified(
                pending: { @MainActor [weak self] in self?.allowsDownloads == true ? library.pending : [] },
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

    func isSaved(_ videoID: String) -> Bool { library.entry(videoID) != nil }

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

    /// The download action on a remote-only row has no remote side effect.
    func download(_ video: Video, onResult: ((LocalSaveResult) -> Void)? = nil) {
        setExcluded(video.id, false)
        keepOnPhone(video, audioOnly: wantsAudioOnlyDownload, onResult: onResult)
    }

    private func keepOnPhone(_ video: Video, audioOnly: Bool, onResult: ((LocalSaveResult) -> Void)?) {
        let id = video.id
        pendingAutoDelete[id] = nil // an explicit re-save must survive old cleanup
        enqueueLocal(id) { eligible in
            let authorized = { @MainActor in eligible() && !self.excludedFromAutoDownload.contains(id) }
            guard authorized() else { onResult?(.superseded); return }
            if self.library.entry(id) == nil {
                await self.library.pin(video, progress: 0, isComplete: false, audioOnly: audioOnly, whileAuthorized: authorized)
            }
            guard authorized() else { onResult?(.superseded); return }
            guard let entry = self.library.entry(id) else { onResult?(.failed); return }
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
