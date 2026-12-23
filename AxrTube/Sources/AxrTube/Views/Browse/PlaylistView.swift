#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Ролики плейлиста или очереди. Дальше играют подряд, начиная с выбранного.
struct PlaylistView: View {
    let id: String
    let title: String

    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var list: PlaylistModel

    init(id: String, title: String, api: InnerTubeAPI) {
        (self.id, self.title) = (id, title)
        _list = State(initialValue: PlaylistModel(id: id, catalog: api))
    }

    private var isQueue: Bool { id == CurrentQueueStore.playlistID }
    private var videos: [Video] { list.videos.filter { store.settings.showShorts || !$0.isShort } }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // Один ролик может встречаться в плейлисте дважды, место в нём — нет.
                ForEach(videos, id: \.playlistIndex) { video in
                    YTVideoCard(video: video, style: .row, currentPlaylistId: id) { play(video) }
                        .onAppear { if video.playlistIndex == videos.last?.playlistIndex { list.loadMore() } }
                }
                footer
            }
        }
        .background(YTColor.background)
        .refreshable { await list.refresh() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isQueue, !videos.isEmpty {
                Button("Очистить очередь", systemImage: "trash", role: .destructive) {
                    Task {
                        await CurrentQueueStore.shared.clear()
                        dismiss()
                    }
                }
            }
        }
        .task { list.open() }
        .accessibilityIdentifier("playlist.view")
    }

    @ViewBuilder private var footer: some View {
        if list.isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(24)
        } else if list.error != nil {
            YTFeedMessage(title: "Не удалось загрузить плейлист", actionTitle: "Повторить", action: list.retry)
        } else if list.canLoadMore {
            Button("Загрузить ещё", action: list.loadMore).padding()
        } else if videos.isEmpty {
            YTFeedMessage(title: isQueue ? "Очередь пуста" : "В плейлисте нет видео", actionTitle: "Обновить") {
                Task { await list.refresh() }
            }
        }
    }

    private func play(_ video: Video) {
        AxrHaptics.shared.perform(.contentSelection)
        Task {
            guard let place = video.playlistIndex else { return player.open(video: video) }
            if isQueue {
                // В очереди могли остаться скрытые Shorts, поэтому она сама и отвечает, что на этом месте.
                let queued = await CurrentQueueStore.shared.videoAt(index: place)
                player.open(video: queued?.id == video.id ? queued! : video.outsidePlaylist)
            } else {
                let start = videos.firstIndex { $0.playlistIndex == place } ?? 0
                player.open(video: await CurrentQueueStore.shared.replaceAll(with: videos, selecting: start) ?? video)
            }
        }
    }
}

private extension Video {
    var outsidePlaylist: Video {
        var video = self
        (video.playlistId, video.playlistIndex) = (nil, nil)
        return video
    }
}
#endif
