#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Всё, что открывается поверх вкладки.
enum AppScreen: Hashable {
    case search
    case channel(String, VideoCardCatalogContext = .standard)
    case playlist(id: String, title: String)
    case section(MobileProfileDestination)
}

extension EnvironmentValues {
    /// Открывает экран в той вкладке, где находится вызвавший.
    @Entry var openScreen: @MainActor (AppScreen) -> Void = { _ in }
}

struct AppScreenView: View {
    let screen: AppScreen
    @Environment(\.innerTubeAPI) private var api

    var body: some View {
        switch screen {
        case .search: SearchView()
        case .channel(let id, let context): ChannelView(id: id, context: context)
        case .playlist(let id, let title): PlaylistView(id: id, title: title, api: api)
        case .section(let section):
            content(of: section)
                .navigationTitle(section.title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder private func content(of section: MobileProfileDestination) -> some View {
        switch section {
        case .channels: YTChannelsView()
        case .history: YTFeedView(.history, api: api)
        case .playlists: YTFeedView(.playlists, api: api)
        case .liked: PlaylistView(id: "LL", title: section.title, api: api)
        case .queue: PlaylistView(id: CurrentQueueStore.playlistID, title: section.title, api: api)
        case .watchLater, .downloads: YTDownloadsView()
        case .rssFeeds: RSSFeedsView()
        case .settings: YTSettingsView()
        }
    }
}

extension MobileProfileDestination {
    var title: String {
        switch self {
        case .channels: "Все подписки"
        case .playlists: "Плейлисты"
        case .history: "История"
        case .watchLater: "Смотреть позже"
        case .liked: "Понравившиеся"
        case .queue: "Очередь"
        case .downloads: "Сохранённое"
        case .rssFeeds: "RSS-ленты"
        case .settings: "Настройки"
        }
    }

    var icon: String {
        switch self {
        case .channels: "person.2"
        case .playlists: "list.bullet.rectangle"
        case .history: "clock.arrow.circlepath"
        case .watchLater: "clock"
        case .liked: "hand.thumbsup"
        case .queue: "text.line.first.and.arrowtriangle.forward"
        case .downloads: "bookmark"
        case .rssFeeds: "dot.radiowaves.left.and.right"
        case .settings: "gearshape"
        }
    }
}

/// Лента Shorts на весь экран.
extension View {
    func shortsPlayer(_ launch: Binding<ShortsLaunch?>) -> some View {
        fullScreenCover(item: launch) { shorts in
            YTShortsPager(videos: shorts.videos, startID: shorts.startID, onClose: { launch.wrappedValue = nil })
                .ignoresSafeArea()
        }
    }
}
#endif
