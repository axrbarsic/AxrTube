#if os(iOS)
import SwiftUI
import AxrTubeCore
@preconcurrency import Translation

/// Вкладки, мини-плеер над ними и страница ролика поверх всего.
struct MainTabView: View {
    @State private var search: SearchModel
    @State private var followed: FollowedChannelsModel
    @State private var selectedTab: YTTab = .home
    @State private var barHeight: CGFloat = 0
    @State private var news = SubscriptionNews.shared
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerStateStore.self) private var playerState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(api: InnerTubeAPI) {
        // Поиск идёт без аккаунта: выдача не зависит от того, кто вошёл.
        _search = State(initialValue: SearchModel(catalog: InnerTubeAPI()))
        _followed = State(initialValue: FollowedChannelsModel(catalog: api))
    }

    private var tabs: [YTTab] { YTTab.visible(hideShorts: !store.settings.showShorts, isCombat: store.settings.policy.isCombat) }
    private var hasMiniPlayer: Bool { playerState.presentation == .miniPlayer }

    var body: some View {
        let transcripts = playerState.vm.russianTranscriptTranslation
        TabView(selection: $selectedTab) {
            ForEach(tabs) { tab in
                YTTabRoot(tab: tab, isSelected: tab == selectedTab).tag(tab)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .environment(\.tabBarHeight, barHeight)
        // Поверх, а не вставкой: вставка обрезала бы ленту, и под стеклом было бы пусто.
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                if hasMiniPlayer {
                    MiniPlayerView {
                        AxrHaptics.shared.perform(.contentSelection)
                        playerState.expand()
                    }
                    .transition(.opacity)
                }
                tabBar
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            .background {
                Group { if selectedTab == .shorts { Color.black } else { ChromeGlass() } }.ignoresSafeArea(edges: .bottom)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hasMiniPlayer)
        .onChange(of: selectedTab) { old, new in AppLog(category: "Screen").notice("[tab] \(old.rawValue) → \(new.rawValue)") }
        .onChange(of: tabs) {
            selectedTab = selectedTab.resolved(hideShorts: !store.settings.showShorts, isCombat: store.settings.policy.isCombat)
        }
        .environment(search)
        .environment(followed)
        .translationTask(transcripts.configuration) { await transcripts.prepareTranslation(using: $0) }
        .background { PlayerCover().frame(width: 0, height: 0) }
    }

    private func hasNews(_ tab: YTTab) -> Bool { tab == .subscriptions && tab != selectedTab && news.hasUnvisited }

    /// Число недокачанных — на вкладке, где лежит скачанное.
    private func showsDownloads(_ tab: YTTab) -> Bool { tab == (tabs.contains(.downloads) ? .downloads : .you) }

    /// Flat, equally spaced YouTube tab bar (not system glass tabs).
    private var tabBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(YTColor.divider).frame(height: 0.5)
            DownloadLine()
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    Button {
                        guard selectedTab != tab else {
                            // YouTube: re-tapping the open tab scrolls to top, then refreshes.
                            NotificationCenter.default.post(name: .ytTabReselected, object: tab.rawValue)
                            return
                        }
                        AxrHaptics.shared.perform(.tabSelection)
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon(selected: selectedTab == tab))
                                .font(.system(size: 22))
                                .frame(height: 26)
                                .overlay(alignment: .topTrailing) {
                                    if hasNews(tab) { Circle().fill(YTColor.accent).frame(width: 9, height: 9).offset(x: 5, y: -1) }
                                    if showsDownloads(tab) { DownloadCount().alignmentGuide(.trailing) { $0[.leading] + 10 }.offset(y: -4) }
                                }
                            Text(tab.title).font(.system(size: 10, weight: selectedTab == tab ? .medium : .regular))
                        }
                        .foregroundStyle(selectedTab == .shorts ? Color.white : YTColor.primaryText)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(hasNews(tab) ? "\(tab.title), есть новое" : tab.title)
                    .accessibilityAddTraits(selectedTab == tab ? [.isSelected] : [])
                    .accessibilityIdentifier("tab.\(tab.rawValue)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("navigation.tabs")
    }
}
#endif
