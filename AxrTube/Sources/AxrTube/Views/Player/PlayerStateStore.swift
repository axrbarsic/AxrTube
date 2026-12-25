#if os(iOS)
import Observation
import UIKit
import AxrTubeCore

private let log = AppLog(category: "Screen")

/// Где сейчас показан плеер. Хранилище живёт столько же, сколько приложение,
/// поэтому звук и картинка не прерываются при переходах между экранами.
@MainActor
@Observable
public final class PlayerStateStore {
    public enum Presentation: Equatable {
        case hidden, inline, miniPlayer, fullScreen
    }

    public let vm: PlaybackViewModel
    let picture: PlayerPictureView

    public private(set) var presentation = Presentation.hidden
    /// Одно посещение страницы ролика: не меняется, когда очередь переходит дальше.
    private(set) var fullScreenRequestID: UUID?
    /// Убирает страницу ролика сразу. Пока она закрывает приложение,
    /// SwiftUI под ней не обновляется и сам её не уберёт.
    @ObservationIgnored var dismissPlayerAction: (() -> Void)?

    @ObservationIgnored private let settingsStore: SettingsStore?
    @ObservationIgnored private var mixesWithOthers: Bool?
    @ObservationIgnored private var appObservers: [any NSObjectProtocol] = []

    /// Остановленный ролик ещё лежит в плеере, но на экране его нет.
    var currentVideo: Video? { presentation == .hidden ? nil : vm.currentVideo }

    public init(api: InnerTubeAPI, settingsStore: SettingsStore? = nil) {
        vm = PlaybackViewModel(api: api, settings: settingsStore?.settings ?? AppSettings())
        picture = PlayerPictureView(player: vm.player)
        self.settingsStore = settingsStore
        vm.saveSettings = { [weak settingsStore] change in
            if let settingsStore { change(&settingsStore.settings) }
        }
        observeApp()
        followSettings()
    }

    // MARK: - Команды

    /// Открывает страницу ролика. Ролик, который уже играет, продолжается с того же места.
    public func play(video: Video) {
        if vm.audioForcedFor == video.id { vm.audioForcedFor = nil }
        start(video, looping: false)
        vm.applyAudioOnlyDecision()
        show(.fullScreen)
    }

    /// Страница ролика с картинкой, даже если включена экономия трафика.
    public func playVideo(video: Video) {
        if !needsLoad(video), vm.requestedAudioOnlyMode || vm.isAudioOnlyMode {
            vm.loopsCurrentItem = false
            vm.setVideoWanted(true)
            show(.fullScreen)
            return
        }
        vm.audioForcedFor = nil
        vm.videoRequestedFor = video.id
        play(video: video)
    }

    /// Только звук: появляется мини-плеер, а экран остаётся прежним.
    public func playAudio(video: Video) {
        // Смена режима у играющего ролика — ещё не команда «Играть».
        let onlyChangesMode = !needsLoad(video) && !vm.requestedAudioOnlyMode
        vm.videoRequestedFor = nil
        vm.audioForcedFor = video.id
        start(video, looping: false, resuming: !onlyChangesMode)
        vm.applyAudioOnlyDecision()
        if presentation != .fullScreen { show(.miniPlayer) }
    }

    /// Играет прямо в карточке ленты.
    public func playInline(video: Video) {
        start(video, looping: true)
        show(.inline)
    }

    public func minimize() {
        if presentation == .fullScreen { show(.miniPlayer) }
    }

    func expand() { show(.fullScreen) }

    func stop(discardItem: Bool = false) {
        guard presentation != .hidden || discardItem else { return }
        vm.stop(discardItem: discardItem)
        show(.hidden)
    }

    private func start(_ video: Video, looping: Bool, resuming: Bool = true) {
        vm.loopsCurrentItem = looping
        if needsLoad(video) {
            vm.load(video: video)
        } else if resuming, !vm.isPlaying, !vm.isLoading {
            vm.togglePlayPause()
        }
    }

    private func needsLoad(_ video: Video) -> Bool {
        guard let item = vm.player.currentItem, item.status != .failed, vm.error == nil, vm.parkedVideoId == nil,
              let current = vm.currentVideo else { return true }
        return !current.hasSamePlaybackSource(as: video)
    }

    private func show(_ next: Presentation) {
        guard presentation != next else { return }
        log.notice("[screen] \(presentation) → \(next)")
        let dismiss = presentation == .fullScreen ? dismissPlayerAction : nil
        if dismiss != nil { dismissPlayerAction = nil }
        fullScreenRequestID = next == .fullScreen ? UUID() : nil
        presentation = next
        dismiss?()
    }

    // MARK: - Приложение и настройки

    /// Следит здесь, а не на странице: её показывает UIKit, и `scenePhase` до неё не доходит.
    private func observeApp() {
        observe(UIApplication.willResignActiveNotification) { $0.handleSceneInactive() }
        observe(UIApplication.didEnterBackgroundNotification) { $0.handleBackground() }
        observe(UIApplication.didBecomeActiveNotification) { $0.handleForeground() }
    }

    private func observe(_ event: Notification.Name, action: @escaping @MainActor (PlaybackViewModel) -> Void) {
        appObservers.append(NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.presentation != .hidden else { return }
                action(self.vm)
            }
        })
    }

    private func followSettings() {
        guard let settingsStore else { return }
        let settings = withObservationTracking { settingsStore.settings } onChange: { [weak self] in
            Task { @MainActor in self?.followSettings() }
        }
        let speedChanged = vm.settings.playbackSpeed != settings.playbackSpeed
        vm.updateSettings(settings)
        if mixesWithOthers != settings.airPlayMixesWithOtherAudio {
            mixesWithOthers = settings.airPlayMixesWithOtherAudio
            vm.route.refreshMixing()
        }
        if speedChanged { vm.setPlaybackSpeed(settings.playbackSpeed) }
    }
}
#endif
