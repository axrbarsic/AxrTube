#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Что открыто поверх страницы ролика. Одновременно открыто только одно.
enum PlayerPanel {
    case settings, quality, speed, sleepTimer, captions, sound
    case transcript, description, comments, upNext
}

/// Страница ролика. Телефон вертикально: видео сверху, подробности снизу.
/// Горизонтально: только видео.
struct PlayerView: View {
    /// Ролик, ради которого страницу открыли; дальше она следует за плеером.
    let video: Video
    let requestID: UUID?

    @Environment(PlayerStateStore.self) var playerState
    @Environment(SettingsStore.self) var store
    @Environment(AuthService.self) var authService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    @State var panel: PlayerPanel?
    @State var owner = YTWatchOwnerModel()
    @State var pictureInPicture = PictureInPicture()
    /// Страница тянется за пальцем вниз, к мини-плееру.
    @State var dragOffset: CGFloat = 0
    @State var seekHint: String?
    /// Стенограмма раскрыта на весь экран.
    @State var showsSpokenStage = false
    /// Положение, выбранное кнопкой; важнее того, как держат телефон.
    @State private var chosenOrientation: ScreenRotation.Side?
    @State private var isOnScreen = false
    /// SwiftUI сообщает об исчезновении страницы и тогда, когда приложение просто свернули.
    @State private var isInBackground = false

    var vm: PlaybackViewModel { playerState.vm }

    /// Полное описание приходит позже. Чужое описание к ролику не прикладываем.
    var currentVideo: Video {
        let playing = vm.currentVideo ?? video
        guard let full = vm.playerInfo?.video, full.id == playing.id else { return playing }
        return full
    }

    var body: some View {
        watchPage
            .statusBarHidden(vm.isLandscape || showsSpokenStage)
            .onAppear(perform: appeared)
            .onDisappear(perform: disappeared)
            .onChange(of: scenePhase) { _, phase in sceneChanged(to: phase) }
            .onChange(of: vm.isPlaying, initial: true) { updatePictureInPicture() }
            .onChange(of: store.settings.pipEnabled) { updatePictureInPicture() }
            .onChange(of: store.settings.landscapeAlwaysPlay) {
                chosenOrientation = nil
                rotate()
            }
            .onChange(of: currentVideo.id) {
                if [.transcript, .description, .comments, .upNext].contains(panel) { panel = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                deviceTurned()
            }
            .environment(\.openURL, OpenURLAction(handler: follow))
    }

    /// Метки времени в описании и комментариях перематывают ролик, остальные ссылки открываются как обычно.
    private func follow(_ link: URL) -> OpenURLAction.Result {
        guard let time = TimeLink.seconds(in: link) else { return .systemAction }
        vm.seek(to: time)
        return .handled
    }

    // MARK: - Появление и исчезновение

    private func appeared() {
        isOnScreen = true
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
        rotate()
    }

    private func disappeared() {
        isOnScreen = false
        guard !isInBackground else { return }
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        // Уже открыта новая страница: старая не должна трогать общий плеер.
        if let requestID, let current = playerState.fullScreenRequestID, current != requestID {
            pictureInPicture.release()
            return
        }
        ScreenRotation.shared.isLandscape = false
        vm.isLandscape = false
        // В мини-плеере и в ленте ролик играет дальше.
        guard ![.miniPlayer, .inline].contains(playerState.presentation) else { return }
        pictureInPicture.release()
        if vm.isPlaying || vm.isLoading { vm.pausePlayback(reason: "watch page closed") }
    }

    private func sceneChanged(to phase: ScenePhase) {
        isInBackground = phase == .background || (isInBackground && phase == .inactive)
        if phase != .active { vm.cancelScrub() }
    }

    private func updatePictureInPicture() {
        if !store.settings.pipEnabled {
            pictureInPicture.stop()
            pictureInPicture.release()
        } else if vm.isPlaying {
            pictureInPicture.attach(to: playerState.picture.playerLayer) { vm.updateNowPlayingInfo() }
        }
    }

    // MARK: - Поворот и закрытие

    func setFullScreen(_ fullScreen: Bool) {
        dragOffset = 0
        chosenOrientation = fullScreen ? .landscape : .portrait
        rotate()
    }

    /// Из полного экрана — на страницу, со страницы — в мини-плеер.
    func close(isFullScreen: Bool) {
        dragOffset = 0
        if isFullScreen {
            setFullScreen(false)
        } else if store.settings.miniPlayerEnabled {
            playerState.minimize()
        } else {
            playerState.stop()
        }
    }

    private func deviceTurned() {
        let device = UIDevice.current.orientation
        guard isOnScreen, device.isValidInterfaceOrientation else { return }
        // Телефон вернули в вертикальное положение: дальше снова решает он.
        if device == .portrait, chosenOrientation == .portrait, !store.settings.landscapeAlwaysPlay {
            chosenOrientation = nil
        }
        rotate()
    }

    private func rotate() {
        let side = chosenOrientation ?? (store.settings.landscapeAlwaysPlay ? .landscape : ScreenRotation.shared.deviceSide)
        vm.isLandscape = side == .landscape
        ScreenRotation.shared.isLandscape = vm.isLandscape
    }
}
#endif
