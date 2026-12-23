#if os(iOS)
import SwiftUI
import AxrTubeCore

/// YouTube iOS video card. Tapping anywhere opens the watch page immediately;
/// there is no inline preview playback and no automatic offline save.
struct YTVideoCard: View {
    enum Style { case large, row }

    let video: Video
    var style: Style = .large
    var currentPlaylistId: String? = nil
    let onSelect: () -> Void

    @Environment(AuthService.self) private var authService
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerStateStore.self) private var player: PlayerStateStore?
    @State private var saved: VideoStateStore.State?
    @State private var library = PinnedStreamLibrary.shared
    @State private var isSwiping = false

    var body: some View {
        if store.settings.combatMode {
            card.modifier(YTCombatSwipe(video: video, isSwiping: $isSwiping))
        } else {
            card
        }
    }

    private var nowPlaying: NowPlaying? { NowPlaying(video, in: player) }

    private var card: some View {
        Button {
            guard !isSwiping else { return }
            AxrHaptics.shared.perform(.contentSelection)
            onSelect()
        } label: {
            if store.settings.combatMode {
                YTCombatCard(title: displayTitle, channel: video.channelTitle, details: details,
                             length: video.formattedDuration, isLive: video.isLive, watched: watched,
                             saved: library.entry(video.id).map(DownloadLibraryList.shortStatus),
                             nowPlaying: nowPlaying, player: player) {
                    YTVideoMenu(video: video, currentPlaylistId: currentPlaylistId)
                }
            } else {
                switch style {
            case .large: largeLayout
            case .row: rowLayout
                }
            }
        }
        .buttonStyle(YTPressStyle())
        .onReceive(NotificationCenter.default.publisher(for: .videoStateDidChange).receive(on: RunLoop.main)) { note in
            guard note.object as? String == video.id else { return }
            Task { saved = await VideoStateStore.shared.state(for: video.id) }
        }
        .task(id: "\(video.id)-\(store.settings.combatMode)") {
            // Прогресс лежит на телефоне, поэтому нужен и в боевом режиме.
            saved = await VideoStateStore.shared.state(for: video.id)
            guard !store.settings.combatMode else { return }
            // Warm stream data while the card is on screen so the tap starts instantly.
            await VideoPreloadCache.shared.prefetch(video.id, categories: store.settings.activeSponsorCategories)
        }
        .accessibilityIdentifier("video.card.\(video.id)")
    }

    // MARK: Layouts

    private var largeLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnail.aspectRatio(16 / 9, contentMode: .fit)
            HStack(alignment: .top, spacing: 12) {
                YTCardAvatar(video: video, size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(YTColor.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(metaLine)
                        .font(.system(size: 12))
                        .foregroundStyle(YTColor.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                YTVideoMenu(video: video, currentPlaylistId: currentPlaylistId)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 18)
        }
        .nowPlayingBackground(nowPlaying)
        .contentShape(Rectangle())
    }

    private var rowLayout: some View {
        HStack(alignment: .top, spacing: 10) {
            thumbnail
                .frame(width: 168, height: 94.5)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(YTColor.primaryText)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(metaLine)
                    .font(.system(size: 12))
                    .foregroundStyle(YTColor.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            YTVideoMenu(video: video, currentPlaylistId: currentPlaylistId)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .nowPlayingBackground(nowPlaying)
        .contentShape(Rectangle())
    }

    // MARK: Pieces

    private var thumbnail: some View {
        ThumbnailFillView(primaryURL: video.thumbnailURL, fallbackURLs: video.thumbnailFallbackURLs)
            .background(YTColor.placeholder)
            .overlay(alignment: .bottomTrailing) { durationBadge.padding(6) }
            .overlay(alignment: .topLeading) {
                if let nowPlaying {
                    NowPlayingLabel(state: nowPlaying)
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.8), in: .rect(cornerRadius: 4, style: .continuous))
                        .padding(6)
                }
            }
            .overlay(alignment: .bottom) { progressBar }
            .clipped()
    }

    @ViewBuilder
    private var durationBadge: some View {
        if video.isLive {
            badge("В ЭФИРЕ", background: YTColor.liveRed)
        } else if !video.formattedDuration.isEmpty {
            badge(video.formattedDuration, background: .black.opacity(0.8))
        }
    }

    private func badge(_ text: String, background: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(background, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    @ViewBuilder
    private var progressBar: some View {
        if nowPlaying != nil, let player {
            NowPlayingBar(player: player)
        } else if let watched { YTWatchedBar(fraction: watched.fraction) }
    }

    private var watched: WatchedProgress? { WatchedProgress(local: saved, video: video) }

    private var displayTitle: String {
        video.title
    }

    private var details: String {
        YouTubeMetaFormatter.details(for: video, published: VideoPublicationFormatter.knownString(for: video))
    }

    private var metaLine: String {
        YouTubeMetaFormatter.metaLine(for: video, published: VideoPublicationFormatter.knownString(for: video))
    }
}

/// Subtle dim on press, like YouTube's cell highlight.
struct YTPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // A light squeeze, like iOS system buttons, instead of dimming.
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Real channel avatar for a card: from the feed when present, otherwise
/// resolved once per channel. Tapping it opens the channel, as in YouTube.
struct YTCardAvatar: View {
    let video: Video
    let size: CGFloat

    @Environment(\.innerTubeAPI) private var api
    @State private var url: URL?

    var body: some View {
        Button {
            guard let id = video.channelId, !id.isEmpty else { return }
            NotificationCenter.default.post(name: .openChannel, object: nil, userInfo: ["channelId": id])
        } label: {
            CachedRemoteImage(url: url ?? video.channelAvatarURL) { image in
                Image(uiImage: image).resizable().scaledToFill()
            } placeholder: {
                    YTChannelAvatar(title: video.channelTitle, size: size)
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(video.channelTitle)
        .task(id: video.channelId) {
            url = await ChannelAvatarCache.shared.avatar(for: video, api: api)
        }
    }
}

/// Letter avatar used until (or when no) real channel image is available.
struct YTChannelAvatar: View {
    let title: String
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(YTColor.avatarFill(for: title))
            .frame(width: size, height: size)
            .overlay {
                Text(title.first.map { String($0).uppercased() } ?? "")
                    .font(.system(size: size * 0.45, weight: .medium))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}
#endif
