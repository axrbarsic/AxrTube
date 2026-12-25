#if os(iOS)
import SwiftUI
import AxrTubeCore

/// The YouTube "Вы" tab: account header, History and Playlists shelves, then
/// rows. Settings open from the gear in the top bar.
struct YTYouView: View {
    typealias Destination = MobileProfileDestination

    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.openScreen) private var openScreen
    @State private var showSignIn = false
    @State private var queueCount = 0
    @State private var history: FeedModel
    @State private var playlists: FeedModel

    private struct HistoryRequest: Equatable {
        let auth: AuthSessionSnapshot
        let historyEnabled: Bool
    }

    private var historyEnabled: Bool { store.settings.historyState == .enabled }
    private var historyRequest: HistoryRequest { HistoryRequest(auth: auth.authSnapshot, historyEnabled: historyEnabled) }

    init(api: InnerTubeAPI) {
        _history = State(initialValue: FeedModel(.history, catalog: api, shelf: .shared))
        _playlists = State(initialValue: FeedModel(.playlists, catalog: api, shelf: .shared))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                accountHeader
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                if auth.isSignedIn {
                    if historyEnabled {
                        shelf(.history, feed: history, style: .video)
                    }
                    shelf(.playlists, feed: playlists, style: .playlist)
                }
                ForEach(Destination.accountEntries(signedIn: auth.isSignedIn).filter { historyEnabled || $0 != .history }, id: \.self) { profileRow($0) }
                Divider().overlay(YTColor.divider).padding(.vertical, 6)
                ForEach(Destination.deviceEntries, id: \.self) { profileRow($0) }
            }
        }
        .background(YTColor.background)
        .tabHeader(showsSettings: true)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .task {
            let count = await CurrentQueueStore.shared.videos.count
            guard !Task.isCancelled else { return }
            queueCount = count
        }
        .task(id: historyRequest) {
            history.isAllowed = historyEnabled
            await history.open(as: auth.authSnapshot)
        }
        .task(id: auth.authSnapshot) { await playlists.open(as: auth.authSnapshot) }
    }

    // MARK: Header

    @ViewBuilder private var accountHeader: some View {
        if auth.isSignedIn {
            HStack(spacing: 14) {
                CachedRemoteImage(url: auth.accountAvatarURL) { image in
                    Image(uiImage: image).resizable().scaledToFill()
                } placeholder: {
                        YTChannelAvatar(title: auth.accountName ?? "?", size: 72)
                }
                .frame(width: 72, height: 72)
                .clipShape(Circle())
                Text(auth.accountName ?? "Аккаунт")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(YTColor.primaryText)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(YTColor.secondaryText)
                    Text("Вы не вошли в аккаунт")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(YTColor.primaryText)
                }
                Text("Войдите, чтобы видеть историю, плейлисты и рекомендации")
                    .font(.system(size: 14))
                    .foregroundStyle(YTColor.secondaryText)
                Button { showSignIn = true } label: {
                    Label("Войти", systemImage: "person.crop.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(YTColor.accent)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .overlay(Capsule().stroke(YTColor.divider))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Shelves

    private enum ShelfStyle { case video, playlist }

    @ViewBuilder
    private func shelf(_ destination: Destination, feed: FeedModel, style: ShelfStyle) -> some View {
        let videos = feed.videos
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(destination.title).font(.system(size: 20, weight: .bold))
                Spacer()
                NavigationLink(value: AppScreen.section(destination)) {
                    Text("Все")
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .overlay(Capsule().stroke(YTColor.divider))
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(YTColor.primaryText)
            .padding(.horizontal, 16)
            if store.settings.policy.isCombat {
                switch style {
                case .video: YTCombatHistory(feed: feed) { open($0, style) }
                case .playlist: YTCombatPlaylists(feed: feed) { open($0, style) }
                }
            } else if videos.isEmpty {
                Text("Пока пусто")
                    .font(.system(size: 13))
                    .foregroundStyle(YTColor.secondaryText)
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(videos.prefix(20)) { video in
                            Button { open(video, style) } label: { shelfTile(video) }
                            .buttonStyle(YTPressStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .padding(.bottom, 18)
    }

    private func open(_ video: Video, _ style: ShelfStyle) {
        switch style {
        case .video: playerRouter.open(video: video)
        case .playlist: openScreen(.playlist(id: video.id, title: video.title))
        }
    }

    private func shelfTile(_ video: Video) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ThumbnailFillView(primaryURL: video.thumbnailURL, fallbackURLs: video.thumbnailFallbackURLs)
                .frame(width: 160, height: 90)
                .background(YTColor.placeholder)
                .watchedMark(video.id)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(video.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(YTColor.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(video.channelTitle)
                .font(.system(size: 12))
                .foregroundStyle(YTColor.secondaryText)
                .lineLimit(1)
        }
        .frame(width: 160, alignment: .leading)
    }

    // MARK: Rows

    private var downloadsDetail: String? {
        let count = PinnedStreamLibrary.shared.entries.count
        return count > 0 ? "\(count)" : nil
    }

    private func detail(_ destination: Destination) -> String? {
        switch destination {
        case .queue: queueCount > 0 ? String(queueCount) : nil
        case .downloads: downloadsDetail
        default: nil
        }
    }

    private func profileRow(_ destination: Destination) -> some View {
        NavigationLink(value: AppScreen.section(destination)) {
            HStack(spacing: 22) {
                Image(systemName: destination.icon)
                    .font(.system(size: 20))
                    .frame(width: 26)
                Text(destination.title).font(.system(size: 16))
                Spacer()
                if let detail = detail(destination) {
                    Text(detail).font(.system(size: 14)).foregroundStyle(YTColor.secondaryText)
                }
            }
            .foregroundStyle(YTColor.primaryText)
            .padding(.horizontal, 16)
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(YTPressStyle())
        .accessibilityIdentifier("you.\(destination)")
    }
}
#endif
