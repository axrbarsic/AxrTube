#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Страница канала: шапка и ролики, новые сверху.
struct ChannelView: View {
    let id: String
    let context: VideoCardCatalogContext

    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var player
    @State private var page = ChannelPageModel()
    @State private var onlyShorts = false
    @State private var isFollowedHere = false
    @State private var shorts: ShortsLaunch?

    private var videos: [Video] {
        page.videos.filter { onlyShorts ? $0.isShort : store.settings.showShorts || !$0.isShort }
    }

    var body: some View {
        ScrollView {
            // Ленивы только сами ролики: вложенные ленивые списки оставляли между собой пустоты.
            VStack(alignment: .leading, spacing: 0) {
                if let channel = page.channel {
                    YTChannelHeader(channel: channel, isFollowedLocally: $isFollowedHere)
                    if store.settings.showShorts {
                        YTChannelTabs(selection: Binding { onlyShorts ? 1 : 0 } set: { onlyShorts = $0 == 1 })
                    }
                }
                if onlyShorts { shortsGrid } else { videoList }
                footer
            }
        }
        .background(YTColor.background)
        .refreshable { await page.refresh() }
        .navigationTitle(page.channel?.title ?? "Канал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let channel = page.channel { sponsorSwitch(channel) } }
        .shortsPlayer($shorts)
        .onAppear { page.open(id) }
        .onChange(of: store.settings.showShorts) { onlyShorts = false }
        .task(id: id) { isFollowedHere = await LocalSubscriptionStore.shared.isFollowing(id) }
        .accessibilityIdentifier("channel.view")
    }

    private var videoList: some View {
        let isCompact = VideoCardLayoutPolicy.variant(for: context, compactCards: store.settings.compactSearchCards) == .compact
        return LazyVStack(spacing: 0) {
            ForEach(videos) { video in
                YTVideoCard(video: video, style: isCompact ? .row : .large) { player.open(video: video) }
                    .onAppear { loadMore(after: video) }
            }
        }
    }

    private var shortsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 2), count: 3), spacing: 2) {
            ForEach(videos) { video in
                Button { shorts = ShortsLaunch(videos: videos, startID: video.id) } label: {
                    ThumbnailFillView(primaryURL: video.thumbnailURL, fallbackURLs: video.thumbnailFallbackURLs)
                        .aspectRatio(9 / 16, contentMode: .fill)
                        .background(YTColor.placeholder)
                        .clipped()
                        .overlay(alignment: .bottomLeading) {
                            Text(video.viewCount.map(YouTubeMetaFormatter.views) ?? "")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .shadow(radius: 2)
                                .padding(6)
                        }
                }
                .buttonStyle(YTPressStyle())
                .onAppear { loadMore(after: video) }
            }
        }
    }

    /// Последний показанный ролик, а не последний загруженный: скрытые Shorts не должны останавливать ленту.
    private func loadMore(after video: Video) {
        if video.id == videos.last?.id { page.loadMore() }
    }

    @ViewBuilder private var footer: some View {
        if page.isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(24)
        } else if page.error != nil {
            YTFeedMessage(title: page.channel == nil ? "Не удалось загрузить канал" : "Не удалось загрузить следующие ролики",
                          actionTitle: "Повторить") {
                if page.channel == nil { page.open(id) } else { page.loadMore() }
            }
        } else if page.canLoadMore, videos.isEmpty {
            YTFeedMessage(title: "Среди загруженных роликов таких нет", actionTitle: "Загрузить ещё", action: page.loadMore)
        } else if videos.isEmpty {
            YTFeedMessage(title: "На канале пока нет видео", actionTitle: "Обновить") { Task { await page.refresh() } }
        }
    }

    private func sponsorSwitch(_ channel: Channel) -> some ToolbarContent {
        let isOff = store.settings.sponsorBlockExcludedChannels[channel.id] != nil
        return ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Toggle("Пропускать рекламные вставки", isOn: Binding { !isOff } set: { isOn in
                    AxrHaptics.shared.perform(.settingsToggle)
                    store.settings.sponsorBlockExcludedChannels[channel.id] = isOn ? nil : channel.title
                })
            } label: {
                Label("Ещё", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("channel.menu")
        }
    }
}
#endif
