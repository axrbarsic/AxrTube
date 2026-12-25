#if os(iOS)
import SwiftUI
import AxrTubeCore

/// История или плейлисты карточками YouTube.
struct YTFeedView: View {
    @State private var feed: FeedModel
    @State private var showSignIn = false
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.openScreen) private var openScreen

    init(_ kind: FeedModel.Kind, api: InnerTubeAPI) {
        _feed = State(initialValue: FeedModel(kind, catalog: api, shelf: .shared))
    }

    private struct Request: Equatable {
        let auth: AuthSessionSnapshot
        let historyAllowed: Bool
    }

    private var historyAllowed: Bool { feed.kind != .history || store.settings.historyState == .enabled }
    private var request: Request { Request(auth: auth.authSnapshot, historyAllowed: historyAllowed) }

    var body: some View {
        let displayed = videos
        Group {
            if !historyAllowed {
                ContentUnavailableView("История отключена", systemImage: "clock")
            } else if !auth.isSignedIn {
                YTSignInPrompt(showSignIn: $showSignIn)
            } else {
                ScrollView {
                    if feed.isLoading && displayed.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }
                    if !displayed.isEmpty {
                        VideoGridSection(
                            videos: displayed,
                            onSelect: select,
                            loadMore: feed.loadMore,
                            catalogContext: .mediaLibrary
                        )
                    }
                    if feed.error != nil {
                        YTFeedMessage(title: "Не удалось загрузить список", actionTitle: "Повторить") {
                            Task { await feed.refresh() }
                        }
                    } else if displayed.isEmpty && !feed.isLoading {
                        if feed.canLoadMore {
                            YTFeedMessage(title: "На этой странице ничего нет", actionTitle: "Загрузить ещё", action: feed.loadMore)
                        } else {
                            YTFeedMessage(title: "Здесь пока ничего нет", actionTitle: "Обновить") {
                                Task { await feed.refresh() }
                            }
                        }
                    }
                }
                .refreshable { await feed.refresh() }
            }
        }
        .background(YTColor.background)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .task(id: request) {
            feed.isAllowed = historyAllowed
            await feed.open(as: auth.authSnapshot)
        }
    }

    private var videos: [Video] {
        FeedCatalogPolicy.visibleVideos(feed.videos, showShorts: store.settings.showShorts)
    }

    private func select(_ video: Video) {
        if video.playlistId == video.id {
            openScreen(.playlist(id: video.id, title: video.title))
        } else {
            playerRouter.open(video: video)
        }
    }
}

/// YouTube's signed-out placeholder for account-bound tabs.
struct YTSignInPrompt: View {
    @Binding var showSignIn: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(YTColor.secondaryText)
            Text("Войдите в аккаунт")
                .font(.headline)
                .foregroundStyle(YTColor.primaryText)
            Text("Здесь появятся ваши подписки, история и плейлисты.")
                .font(.subheadline)
                .foregroundStyle(YTColor.secondaryText)
                .multilineTextAlignment(.center)
            Button("Войти") { showSignIn = true }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .foregroundStyle(YTColor.accent)
                .overlay(Capsule().stroke(YTColor.divider))
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
