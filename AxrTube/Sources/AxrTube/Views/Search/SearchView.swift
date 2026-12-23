#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Поиск: пока набирают — подсказки, потом выдача в порядке YouTube.
struct SearchView: View {
    @Environment(SearchModel.self) private var search
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var player
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.openScreen) private var openScreen
    @State private var channels = ChannelSearchModel()
    @State private var shorts: ShortsLaunch?
    @FocusState private var isTyping: Bool

    /// Каналы ищутся отдельным запросом и только без фильтров.
    private var channelQuery: String? { search.filter.isDefault ? search.activeQuery : nil }

    private var videos: [Video] {
        FeedCatalogPolicy.visibleVideos(search.results, showShorts: store.settings.showShorts).filter { video in
            !(store.settings.hideLiveShorts && video.isLive && video.isShort)
                && !(store.settings.hideVideoPremieres && video.isUpcoming)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SearchBar(isTyping: $isTyping)
            if isTyping || search.activeQuery == nil {
                SearchHints { isTyping = false }
            } else {
                results
            }
        }
        .background(YTColor.background)
        .toolbar(.hidden, for: .navigationBar)
        .shortsPlayer($shorts)
        .task(id: channelQuery) {
            channels.reset()
            if let channelQuery { await channels.load(channelQuery, api: api) }
        }
        .task(id: search.query) { await search.suggest() }
        .onChange(of: search.query) { leaveIfEmpty() }
        .onAppear {
            leaveIfEmpty()
            if search.activeQuery == nil { isTyping = true }
        }
    }

    private func leaveIfEmpty() {
        if search.activeQuery != nil, search.query.trimmingCharacters(in: .whitespaces).isEmpty { search.leave() }
    }

    private var results: some View {
        let videos = videos, found = channels.channels(for: channelQuery)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(found) { channel in
                    YTSearchChannelRow(channel: channel) { openScreen(.channel(channel.id, .search)) }
                }
                ForEach(videos) { video in
                    YTVideoCard(video: video) { open(video, among: videos) }
                        .onAppear { if video.id == videos.last?.id { search.loadMore() } }
                }
                footer(isEmpty: videos.isEmpty, hasChannels: !found.isEmpty)
            }
        }
        .refreshable { await reload() }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("search.results")
    }

    @ViewBuilder private func footer(isEmpty: Bool, hasChannels: Bool) -> some View {
        if search.isLoading, isEmpty {
            ForEach(0..<3, id: \.self) { _ in YTVideoCardSkeleton() }
        } else if search.isLoading || channels.isSearching(channelQuery) {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if search.error != nil || (channels.hasFailed && isEmpty) {
            YTFeedMessage(title: "Не удалось загрузить результаты", actionTitle: "Повторить") { Task { await reload() } }
        } else if search.canLoadMore {
            // Все ролики страницы могли быть скрыты настройками, тогда сама лента дальше не пойдёт.
            YTFeedMessage(title: isEmpty ? "На этой странице нет подходящих роликов" : "Есть ещё результаты",
                          actionTitle: "Загрузить ещё", action: search.loadMore)
        } else if isEmpty, !hasChannels {
            ContentUnavailableView.search(text: search.activeQuery ?? "")
        }
    }

    private func reload() async {
        await search.refresh()
        if let channelQuery { await channels.load(channelQuery, api: api) }
    }

    /// Играет только выбранный ролик, дальше идут рекомендации к нему.
    private func open(_ video: Video, among videos: [Video]) {
        if video.playlistId == video.id {
            openScreen(.playlist(id: video.id, title: video.title))
        } else if video.isShort {
            shorts = ShortsLaunch(videos: videos.filter(\.isShort), startID: video.id)
        } else {
            player.open(video: video)
        }
    }
}
#endif
