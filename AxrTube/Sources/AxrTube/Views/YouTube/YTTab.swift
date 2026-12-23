#if os(iOS)
import SwiftUI
import AxrTubeCore

typealias YTTab = MobileAppTab

extension MobileAppTab {
    var title: String {
        switch self {
        case .home: "Главная"
        case .shorts: "Shorts"
        case .subscriptions: "Подписки"
        case .downloads: "Скачанное"
        case .you: "Вы"
        }
    }

    /// Outline icon; YouTube fills the icon of the selected tab.
    func icon(selected: Bool) -> String {
        switch self {
        case .home: selected ? "house.fill" : "house"
        case .shorts: selected ? "play.square.stack.fill" : "play.square.stack"
        case .subscriptions: selected ? "play.rectangle.on.rectangle.fill" : "play.rectangle.on.rectangle"
        case .downloads: selected ? "arrow.down.circle.fill" : "arrow.down.circle"
        case .you: selected ? "person.crop.circle.fill" : "person.crop.circle"
        }
    }

    var icon: String { icon(selected: false) }
}

/// Одна вкладка: верхняя панель, содержимое и открытые поверх экраны.
struct YTTabRoot: View {
    let tab: YTTab
    let isSelected: Bool

    @Environment(\.innerTubeAPI) private var api
    @State private var path: [AppScreen] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if tab != .shorts {
                    YTTopBar(onSearch: { open(.search) }, onSettings: tab == .you ? { open(.section(.settings)) } : nil)
                }
                content
            }
            .background(tab == .shorts ? Color.black : YTColor.background)
            .overlay(alignment: .topTrailing) { if tab == .shorts { shortsSearch } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: AppScreen.self) { AppScreenView(screen: $0) }
        }
        .environment(\.openScreen, open)
        // Уведомление слышат все вкладки, а отвечает только та, что на экране.
        .onReceive(NotificationCenter.default.publisher(for: .openChannel)) { note in
            guard isSelected, let id = note.userInfo?["channelId"] as? String, !id.isEmpty else { return }
            open(.channel(id))
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToSearch)) { _ in
            if isSelected { open(.search) }
        }
    }

    /// Уже открытый экран второй раз поверх себя не ложится.
    private func open(_ screen: AppScreen) {
        if path.last != screen { path.append(screen) }
    }

    private var shortsSearch: some View {
        Button { open(.search) } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .shadow(radius: 3)
        }
        .padding(.trailing, 6)
        .accessibilityLabel("Поиск")
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .home: YTHomeFeedView(api: api)
        case .shorts:
            if isSelected { YTShortsTabView(api: api) } else { Color.black }
        case .subscriptions: YTSubscriptionsView(api: api, isSelected: isSelected)
        case .downloads: YTCombatDownloadsView()
        case .you: YTYouView(api: api)
        }
    }
}
#endif
