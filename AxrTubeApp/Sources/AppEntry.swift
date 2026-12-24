import SwiftUI
import AxrTube
import AxrTubeCore

@main
struct AxrTubeApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var parts = AppParts.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(parts.account)
                .environment(parts.settings)
                .environment(parts.player)
                .environment(parts.router)
                .environment(\.innerTubeAPI, parts.api)
                .modifier(SharedItemNotice(inbox: parts.inbox))
                .task(id: parts.account.authSnapshot) { await parts.accountChanged() }
                .onChange(of: parts.account.accountID) { parts.inbox.authDidChange() }
                .onChange(of: parts.settings.settings.dynamicIslandMode, initial: true) {
                    parts.router.playbackLiveActivity.settingDidChange()
                }
                .onChange(of: scenePhase, initial: true) {
                    AppWatch.shared.set(isOnScreen: scenePhase == .active)
                    parts.inbox.setActive(scenePhase == .active)
                    if scenePhase == .active {
                        parts.account.handleForeground()
                        DownloadGrace.shared.end()
                    }
                    if scenePhase == .background {
                        NewsWakeups.plan()
                        DownloadGrace.shared.begin()
                    }
                }
                .onOpenURL { link in
                    if !parts.inbox.handleOpenURL(link), let id = AppLink.videoID(in: link) { parts.open(id) }
                }
        }
    }
}

/// Общие части приложения: создаются один раз при запуске и живут до закрытия.
@MainActor
final class AppParts {
    /// Нужен и без экрана: система может разбудить приложение в фоне.
    static let shared = AppParts()

    let api: InnerTubeAPI
    let account: AuthService
    let settings: SettingsStore
    let player: PlayerStateStore
    let router: PlayerRouter
    let inbox: ShareIntentCoordinator

    private init() {
        AppWatch.shared.start()
        PlaybackMetricsMonitor.start()
        (api, account, settings) = (InnerTubeAPI(), AuthService(), SettingsStore())
        player = PlayerStateStore(api: api, settingsStore: settings)
        let router = PlayerRouter(playerState: player, settingsStore: settings)
        self.router = router
        inbox = ShareIntentCoordinator(api: api, auth: account) { router.open(video: $0) }
    }

    func accountChanged() async {
        let snapshot = account.authSnapshot
        player.vm.applyAuthSnapshot(snapshot)
        await api.applyAuthSnapshot(snapshot)
        inbox.authDidChange()
    }

    func open(_ videoID: String) { router.open(video: Video(id: videoID, title: "", channelTitle: "")) }
}

/// Сообщает, если присланное через «Поделиться» не удалось обработать.
private struct SharedItemNotice: ViewModifier {
    @Bindable var inbox: ShareIntentCoordinator

    func body(content: Content) -> some View {
        content.alert(
            inbox.notice?.title ?? "",
            isPresented: Binding { inbox.notice != nil } set: { if !$0 { inbox.notice = nil } },
            presenting: inbox.notice
        ) { notice in
            if notice.canRetry { Button("Повторить") { inbox.retry() } }
            Button(notice.canRetry ? "Отмена" : "Понятно", role: .cancel) {}
        } message: { Text($0.message) }
    }
}
