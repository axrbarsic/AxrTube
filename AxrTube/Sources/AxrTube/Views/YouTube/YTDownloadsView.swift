#if os(iOS)
import SwiftUI
import AxrTubeCore

/// «Сохранённое» on iPhone: YouTube «Смотреть позже» merged with what is on
/// the phone in one YouTube-style list with filters.
struct YTDownloadsView: View {
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(PlayerStateStore.self) private var playerState
    @Environment(\.innerTubeAPI) private var api
    @State private var library = PinnedStreamLibrary.shared
    @State private var pendingDelete: DownloadLibraryItem?
    @State private var confirmDeleteAll = false
    @State private var transcriptVideo: Video?
    @State private var saved = SavedStreamService.shared
    @State private var filter: DownloadLibraryList.Filter = .all
    @State private var saveMessage: String?

    private var items: [DownloadLibraryItem] {
        DownloadLibraryList.items(saved: library.entries, watchLater: saved.watchLater)
    }

    var body: some View {
        let all = items
        let items = all.filter(filter.includes)
        let playingRowID = activeRowID(in: items)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if saved.syncError != nil {
                    YTFeedMessage(title: "Не удалось обновить «Смотреть позже»", actionTitle: "Повторить") {
                        Task { await saved.retryWatchLater() }
                    }
                    .accessibilityIdentifier("saved.syncError")
                }
                if all.isEmpty {
                    empty
                } else {
                    header(all)
                    chips
                    if items.isEmpty {
                        Text("Ничего не найдено")
                            .font(.system(size: 14))
                            .foregroundStyle(YTColor.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                    ForEach(items) { item in
                        let playing = playingRowID == item.id
                        YTDownloadRow(item: item, isNowPlaying: playing, actions: actions(for: item))
                        if playing { YTDownloadNowPlaying(vm: playerState.vm) }
                    }
                }
                if saved.hasMoreWatchLater {
                    Button("Загрузить ещё из «Смотреть позже»") { Task { await saved.loadMoreWatchLater() } }
                        .disabled(saved.isSyncing)
                        .accessibilityIdentifier("saved.loadMore")
                }
            }
            .padding(.bottom, 24)
        }
        .background(YTColor.background)
        .toast(message: $saveMessage)
        .refreshable { await saved.syncWatchLater(force: true) }
        .task { await saved.syncWatchLater() }
        .navigationTitle("Сохранённое")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            Menu {
                NavigationLink {
                    YTStorageSettingsView()
                } label: {
                    Label("Хранилище", systemImage: "internaldrive")
                }
                if !all.isEmpty {
                    Button("Удалить всё с телефона", role: .destructive) { confirmDeleteAll = true }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityIdentifier("saved.menu")
        }
        .confirmationDialog("Удалить «\(pendingDelete?.title ?? "")»?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let item = pendingDelete { delete([item]) }
                pendingDelete = nil
            }
            Button("Отмена", role: .cancel) { pendingDelete = nil }
        }
        .confirmationDialog("Удалить все ролики с телефона?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Удалить все", role: .destructive) { delete(all.filter { $0.source != .watchLater }, keepWatchLater: true) }
            Button("Отмена", role: .cancel) {}
        }
        .fullScreenCover(item: $transcriptVideo) { video in
            if video.id != playerState.currentVideo?.id {
                SavedVideoTranscriptPanel(video: video, api: api,
                                          translation: playerState.vm.russianTranscriptTranslation) {
                    transcriptVideo = nil
                }
                .preferredColorScheme(settingsStore.settings.appearance.colorScheme)
            } else {
                CurrentPlaybackTranscriptPanel { transcriptVideo = nil }
            }
        }
    }

    private func activeRowID(in items: [DownloadLibraryItem]) -> String? {
        guard let current = playerState.currentVideo else { return nil }
        return items.first { $0.videoID == current.id }?.id
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DownloadLibraryList.Filter.allCases, id: \.self) { item in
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
                .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private func header(_ items: [DownloadLibraryItem]) -> some View {
        let bytes = items.reduce(Int64(0)) { $0 + $1.bytes }
        return Text("\(items.count) \(Self.videosWord(items.count)) · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))")
            .font(.system(size: 13))
            .foregroundStyle(YTColor.secondaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(YTColor.secondaryText)
            Text("Здесь пусто")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(YTColor.primaryText)
            Text("Нажмите «Сохранить» под видео: ролик попадёт в «Смотреть позже» и будет доступен без интернета.")
                .font(.system(size: 14))
                .foregroundStyle(YTColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 120)
    }

    // MARK: Actions

    private func actions(for item: DownloadLibraryItem) -> YTDownloadRow.Actions {
        YTDownloadRow.Actions(
            play: { play(item, withVideo: false) },
            // Из готового звукового файла картинку взять неоткуда.
            watchVideo: library.entry(item.videoID)?.file?.kind == .audio ? nil : { play(item, withVideo: true) },
            transcript: { transcriptVideo = video(item) },
            download: item.source == .watchLater ? {
                saved.download(watchLaterVideo(item)) { result in
                    if let message = result.message { saveMessage = message }
                }
            } : nil,
            delete: { pendingDelete = item }
        )
    }

    /// Tap plays sound only and stays in the list; «Смотреть видео» opens
    /// the watch page with the picture.
    private func play(_ item: DownloadLibraryItem, withVideo: Bool) {
        AxrHaptics.shared.perform(.downloadSelection)
        let video = video(item)
        if withVideo {
            playerRouter.openWithVideo(video: video)
        } else {
            playerRouter.playAudio(video: video)
        }
    }

    private func video(_ item: DownloadLibraryItem) -> Video {
        library.playable(item.videoID) ?? watchLaterVideo(item)
    }

    private func watchLaterVideo(_ item: DownloadLibraryItem) -> Video {
        saved.watchLater.first { $0.id == item.videoID }
            ?? Video(id: item.videoID, title: item.title, channelTitle: item.channelTitle,
                     thumbnailURL: item.thumbnailURL, duration: item.duration)
    }

    /// Removes from «Сохранённое» (phone and «Смотреть позже»). `keepWatchLater`
    /// only frees the phone ("Удалить всё с телефона").
    private func delete(_ items: [DownloadLibraryItem], keepWatchLater: Bool = false) {
        AxrHaptics.shared.perform(.primaryAction)
        for item in items {
            if item.source == .saved, playerState.vm.currentVideo?.id == item.videoID,
               playerState.vm.playsFromLibrary { playerState.stop(discardItem: true) }
            if keepWatchLater {
                saved.removeLocal(item.videoID)
            } else {
                saved.remove(item.videoID)
            }
        }
    }

    static func videosWord(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return "ролик" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "ролика" }
        return "роликов"
    }
}
#endif
