#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Home renders topic chips, service-ranked video cards and a Shorts shelf.
struct YTHomeFeedView: View {
    @State private var model: YouTubeHomeFeedModel
    @State private var shorts: ShortsLaunch?
    @State private var isAtTop = true
    @State private var isVisible = false
    @State private var completion: [String: Bool] = [:]
    /// Обновление повторным тапом по вкладке показывает тот же индикатор, что и свайп.
    @State private var isTabRefreshing = false
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.openScreen) private var openScreen
    @Environment(\.scenePhase) private var scenePhase

    private static let topID = "home.top"

    init(api: InnerTubeAPI) {
        _model = State(initialValue: YouTubeHomeFeedModel(api: api))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    chips
                    if isTabRefreshing {
                        ProgressView().controlSize(.regular)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .accessibilityIdentifier("home.refreshing")
                    }
                    feed
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top < 8
            } action: { _, atTop in
                isAtTop = atTop
            }
            .refreshable { await model.refresh() }
            .onChange(of: model.replacementID) { _, _ in
                proxy.scrollTo(Self.topID, anchor: .top)
            }
            .onReceive(NotificationCenter.default.publisher(for: .ytTabReselected)) { note in
                guard (note.object as? String) == YTTab.home.rawValue else { return }
                if isAtTop {
                    refreshFromTab()
                } else {
                    withAnimation { proxy.scrollTo(Self.topID, anchor: .top) }
                }
            }
        }
        .background(YTColor.background)
        .shortsPlayer($shorts)
        .trackCompletion($completion)
        .task(id: auth.authSnapshot) {
            await model.applyAuthSnapshot(auth.authSnapshot)
        }
        .onAppear {
            isVisible = true
            refreshVisibleSnapshotIfStale()
        }
        .onDisappear { isVisible = false }
        .onChange(of: scenePhase) { _, _ in
            refreshVisibleSnapshotIfStale()
        }
        .onReceive(NotificationCenter.default.publisher(for: .hideVideoFromFeed)) { note in
            if let id = note.userInfo?["videoId"] as? String { model.remove(videoID: id) }
        }
        .accessibilityIdentifier("home.feed")
    }

    /// Повторные тапы во время обновления не начинают его заново.
    private func refreshFromTab() {
        guard !isTabRefreshing, !model.isLoading else { return }
        AxrHaptics.shared.perform(.contentSelection)
        withAnimation(.easeOut(duration: 0.2)) { isTabRefreshing = true }
        Task {
            await model.refresh()
            withAnimation(.easeOut(duration: 0.2)) { isTabRefreshing = false }
        }
    }

    private func refreshVisibleSnapshotIfStale() {
        // The auth task owns the first load. Don't replace rows under someone
        // who returns from background partway down Home.
        // В боевом режиме лента обновляется только по жесту пользователя.
        guard !store.settings.combatMode, isVisible, isAtTop, scenePhase == .active, model.loadedAt != nil else { return }
        model.refreshIfStale()
    }

    // MARK: Chips

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(YouTubeHomeChip.allCases) { chip in
                    let selected = chip == model.chip
                    Button {
                        AxrHaptics.shared.perform(.segmentSelection)
                        model.select(chip)
                    } label: {
                        Text(chip.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(selected ? YTColor.chipSelectedText : YTColor.primaryText)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(selected ? YTColor.chipSelected : YTColor.chip,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.chip.\(chip.rawValue)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: Feed

    @ViewBuilder
    private var feed: some View {
        let items = regularVideos
        let shelfVideos = shortsShelf
        if items.isEmpty && shelfVideos.isEmpty {
            emptyFeed
        } else {
            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(YTColor.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            let shelfAfter = min(2, items.count)
            let prefetchIDs = Set([items.dropLast(4).last?.id, items.last?.id].compactMap { $0 })
            ForEach(items.prefix(shelfAfter)) { card($0, prefetchIDs: prefetchIDs) }
            if !shelfVideos.isEmpty {
                YTShortsShelf(videos: shelfVideos) { video in
                    shorts = ShortsLaunch(videos: shelfVideos, startID: video.id)
                }
            }
            ForEach(items.dropFirst(shelfAfter)) { card($0, prefetchIDs: prefetchIDs) }
            if model.isLoadingMore {
                pagingProgress
            } else if model.hasMore && !model.isLoading {
                Button {
                    model.loadMore()
                } label: {
                    Text(model.didFailLoadingMore ? "Не удалось загрузить ещё. Повторить" : "Загрузить ещё")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(YTColor.accent)
                .accessibilityIdentifier("home.loadMore")
            }
        }
    }

    @ViewBuilder
    private var emptyFeed: some View {
        if model.isLoading || (model.loadedAt == nil && model.errorMessage == nil) {
            ForEach(0..<3, id: \.self) { _ in YTVideoCardSkeleton() }
        } else if let error = model.errorMessage {
            YTFeedMessage(title: error, actionTitle: "Повторить") { model.load() }
        } else if model.isLoadingMore {
            pagingProgress
        } else if model.hasMore {
            YTFeedMessage(
                title: model.didFailLoadingMore ? "Не удалось загрузить ещё" : "На этой странице нет подходящих роликов",
                actionTitle: model.didFailLoadingMore ? "Повторить" : "Загрузить ещё",
                action: model.loadMore
            )
            .accessibilityIdentifier("home.loadMore")
        } else {
            YTFeedMessage(
                title: "Здесь пока ничего нет",
                actionTitle: "Обновить"
            ) { model.load() }
        }
    }

    private var pagingProgress: some View {
        ProgressView().frame(maxWidth: .infinity).padding()
            .accessibilityIdentifier("home.loadingMore")
    }

    private func card(_ video: Video, prefetchIDs: Set<String>) -> some View {
        YTVideoCard(video: video, onSelect: { open(video) })
            .onAppear {
                if prefetchIDs.contains(video.id) && !model.didFailLoadingMore { model.loadMore() }
            }
    }

    // MARK: Filtering

    private var regularVideos: [Video] {
        visibility.apply(to: FeedCatalogPolicy.visibleVideos(model.regularVideos, showShorts: store.settings.showShorts))
    }

    private var shortsShelf: [Video] {
        guard store.settings.showShorts else { return [] }
        return visibility.apply(to: model.shorts)
    }

    private var visibility: FeedVisibility { FeedVisibility(settings: store.settings, completion: completion) }

    private func open(_ video: Video) {
        if video.playlistId == video.id {
            openScreen(.playlist(id: video.id, title: video.title))
        } else {
            playerRouter.open(video: video)
        }
    }
}

/// Videos handed to the Shorts pager from a shelf.
struct ShortsLaunch: Identifiable {
    let videos: [Video]
    let startID: String
    var id: String { startID }
}

/// Centered message with one action, used for empty and error feeds.
struct YTFeedMessage: View {
    let title: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(YTColor.primaryText)
                .multilineTextAlignment(.center)
            Button(action: action) {
                Text(actionTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(YTColor.primaryText)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(YTColor.chip, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 64)
    }
}

/// Grey placeholder card shown while the first page loads.
struct YTVideoCardSkeleton: View {
    @Environment(SettingsStore.self) private var store
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if store.settings.combatMode { textOnly } else { withCover }
        }
        // Gentle breathing while loading, like YouTube's placeholders.
        .opacity(dim ? 0.55 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true }
        }
        .accessibilityHidden(true)
    }

    private var withCover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(YTColor.placeholder).aspectRatio(16 / 9, contentMode: .fit)
            HStack(alignment: .top, spacing: 12) {
                Circle().fill(YTColor.placeholder).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4).fill(YTColor.placeholder).frame(height: 14)
                    RoundedRectangle(cornerRadius: 4).fill(YTColor.placeholder).frame(width: 180, height: 12)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 18)
    }

    private var textOnly: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 4).fill(YTColor.placeholder).frame(height: 18)
            RoundedRectangle(cornerRadius: 4).fill(YTColor.placeholder).frame(width: 160, height: 18)
            RoundedRectangle(cornerRadius: 4).fill(YTColor.placeholder).frame(width: 220, height: 12)
        }
        .padding(16)
        .overlay(alignment: .bottom) { Rectangle().fill(YTColor.divider).frame(height: 1) }
    }
}
#endif
