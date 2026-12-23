#if os(iOS)
import SwiftUI
import AxrTubeCore

private extension SubscriptionFeedFilter {
    var title: String {
        switch self {
        case .all: "Все"
        case .today: "Сегодня"
        case .videos: "Видео"
        case .shorts: "Shorts"
        case .live: "Трансляции"
        }
    }
}

/// YouTube "Подписки": a strip of channel avatars with "Все", filter chips,
/// then the newest uploads of subscribed channels. Guests see the channels
/// they follow on this device.
struct YTSubscriptionsView: View {
    @State private var feed: FeedModel
    @State private var filter: SubscriptionFeedFilter = .all
    @State private var shorts: ShortsLaunch?
    @State private var isAtTop = true
    @State private var completion: [String: Bool] = [:]
    @Environment(FollowedChannelsModel.self) private var followed
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.openScreen) private var openScreen

    private static let topID = "subs.top"

    init(api: InnerTubeAPI) {
        _feed = State(initialValue: FeedModel(.subscriptions, catalog: api))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    channelStrip
                    chips
                    content
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top < 8
            } action: { _, atTop in isAtTop = atTop }
            .refreshable { await reload() }
            .onReceive(NotificationCenter.default.publisher(for: .ytTabReselected)) { note in
                guard (note.object as? String) == YTTab.subscriptions.rawValue else { return }
                if isAtTop { Task { await reload() } } else { withAnimation { proxy.scrollTo(Self.topID, anchor: .top) } }
            }
        }
        .background(YTColor.background)
        .shortsPlayer($shorts)
        .trackCompletion($completion)
        .task(id: auth.authSnapshot) {
            async let videos: Void = feed.open(as: auth.authSnapshot)
            async let channels: Void = followed.open(as: auth.authSnapshot)
            _ = await (videos, channels)
        }
        .onChange(of: store.settings.showShorts) { _, show in
            guard !show else { return }
            if filter == .shorts { filter = .all }
            shorts = nil
        }
        .accessibilityIdentifier("subscriptions.feed")
    }

    // MARK: Channels strip

    @ViewBuilder private var channelStrip: some View {
        let channels = PinnedChannelStore.shared.orderedChannels(followed.channels)
        if !channels.isEmpty {
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(channels) { item in
                            Button { openScreen(.channel(item.id, .mediaLibrary)) } label: {
                                VStack(spacing: 6) {
                                    CachedRemoteImage(url: item.thumbnailURL) { image in
                                        Image(uiImage: image).resizable().scaledToFill()
                                    } placeholder: {
                                            YTChannelAvatar(title: item.title, size: 56)
                                    }
                                    .frame(width: 56, height: 56)
                                    .clipShape(Circle())
                                    Text(item.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(YTColor.secondaryText)
                                        .lineLimit(1)
                                        .frame(width: 64)
                                }
                            }
                            .buttonStyle(YTPressStyle())
                        }
                    }
                    .padding(.leading, 12)
                }
                Button("Все") { openScreen(.section(.channels)) }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(YTColor.accent)
                    .padding(.horizontal, 14)
            }
            .padding(.vertical, 10)
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SubscriptionFeedFilter.allCases.filter { store.settings.showShorts || $0 != .shorts }) { item in
                    let selected = item == filter
                    Button {
                        AxrHaptics.shared.perform(.segmentSelection)
                        filter = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(selected ? YTColor.chipSelectedText : YTColor.primaryText)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(selected ? YTColor.chipSelected : YTColor.chip,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    // MARK: Feed

    @ViewBuilder private var content: some View {
        let items = filtered
        if items.isEmpty && feed.isLoading {
            ForEach(0..<3, id: \.self) { _ in YTVideoCardSkeleton() }
        } else if items.isEmpty {
            if feed.isLoadingMore {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if feed.hasMore {
                YTFeedMessage(title: feed.error == nil ? "В загруженной части ленты нет подходящих видео" : "Не удалось загрузить следующую страницу",
                              actionTitle: "Показать ещё") { feed.loadMore() }
            } else {
                YTFeedMessage(title: emptyTitle, actionTitle: "Обновить") { Task { await reload() } }
            }
        } else {
            if let error = feed.error {
                Text(error.localizedDescription).font(.footnote).foregroundStyle(YTColor.secondaryText).padding(.horizontal)
            }
            if filter == .shorts {
                YTShortsShelf(videos: items) { video in shorts = ShortsLaunch(videos: items, startID: video.id) }
            } else {
                ForEach(items) { video in
                    YTVideoCard(video: video, onSelect: { playerRouter.open(video: video) })
                        .onAppear {
                            if video.id == items.last?.id, feed.error == nil { feed.loadMore() }
                        }
                }
            }
            // Works even if the last card didn't change after a filtered page, or
            // is in the horizontal Shorts shelf and has no vertical row sentinel.
            if feed.isLoadingMore {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if feed.canLoadMore {
                Button("Показать ещё") { feed.loadMore() }.frame(maxWidth: .infinity).padding()
            }
        }
    }

    private var emptyTitle: String {
        if let error = feed.error { return error.localizedDescription }
        if filter != .all { return "Для этого фильтра нет видео" }
        if !auth.isSignedIn, !followed.isLoading, followed.channels.isEmpty {
            return "Подпишитесь на каналы, чтобы видеть их новые видео"
        }
        return "Нет новых видео"
    }

    private var filtered: [Video] {
        FeedVisibility(settings: store.settings, completion: completion)
            .apply(to: filter.apply(to: feed.videos, showShorts: store.settings.showShorts))
    }

    private func reload() async {
        async let videos: Void = feed.refresh()
        async let channels: Void = followed.refresh()
        _ = await (videos, channels)
    }
}
#endif
