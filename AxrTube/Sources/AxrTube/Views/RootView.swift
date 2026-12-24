#if os(iOS)
import SwiftUI
import AxrTubeCore

// MARK: - RootView
//
// Корень приложения: оформление, общие уведомления и запуск служб.

public struct RootView: View {
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(\.innerTubeAPI) private var api
    @Environment(PlayerStateStore.self) private var playerState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var sceneColorScheme
    @State private var saved = SavedStreamService.shared
    @State private var downloadToast: String?

    public init() {}

    public var body: some View {
        MainTabView(api: api)
        .axrScreenSurface()
        .foregroundColor(store.settings.appearance == .matrix ? YTColor.matrixBodyText : nil)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            store.pinLegacyPhoneAppearance(systemScheme: sceneColorScheme)
        }
        .onChange(of: store.settings.appearance, initial: true) { _, appearance in
            YTTheme.shared.set(isMatrix: appearance == .matrix, greenCovers: store.settings.greenCovers)
        }
        .onChange(of: store.settings.greenCovers) { _, green in
            YTTheme.shared.set(isMatrix: store.settings.appearance == .matrix, greenCovers: green)
        }
        .onChange(of: saved.notice) { _, message in
            guard let message else { return }
            downloadToast = message
            saved.notice = nil
        }
        .toast(message: $downloadToast, duration: 4, bottomPadding: 100)
        .task {
            saved.start(api: api, settings: { store.settings }, auth: { auth.authSnapshot })
            await FreshDownloads.shared.watch(api, settings: { store.settings }, auth: { auth.authSnapshot })
        }
        .task { WebCommentAuth.shared.start() }
        .task(id: NewsCheckKey(isActive: scenePhase == .active, snapshot: auth.authSnapshot)) {
            // В боевом режиме на платной сети лишних запросов нет.
            guard scenePhase == .active, !store.settings.combatMode || !NetworkPathObserver.shared.isMobile else { return }
            await SubscriptionNewsCheck.shared.run(api, as: auth.authSnapshot)
        }
        .onChange(of: playerState.currentVideo?.id) { _, id in
            if let id { SubscriptionNews.shared.markOpened(id) }
        }
        .onChange(of: auth.authSnapshot) { _, snapshot in
            if snapshot.phase == .signedOut { KnownSubscriptions.shared.forget(); SubscriptionNews.shared.forget() }
            SavedStreamService.shared.authenticationChanged()
        }
        .onChange(of: store.settings.combatMode, initial: true) { old, active in
            if old != active {
                downloadToast = active ? "Боевой режим: только звук" : "Боевой режим выключен"
            }
        }
        .task(id: store.settings.combatMode) {
            await SavedStreamService.shared.reconcileTrafficMode()
        }
        .task(id: store.settings.offlineStorageLimitMB) {
            await HLSCachingProxy.shared.setCacheCeiling(megabytes: store.settings.offlineStorageLimitMB)
        }
    }

}

private struct NewsCheckKey: Equatable {
    let isActive: Bool
    let snapshot: AuthSessionSnapshot
}
#endif
