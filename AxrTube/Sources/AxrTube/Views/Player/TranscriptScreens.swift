#if os(iOS)
import SwiftUI
import AxrTubeCore

@MainActor
struct CurrentPlaybackTranscriptPanel: View {
    @Environment(PlayerStateStore.self) var playerState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(\.innerTubeAPI) var api
    let onDismiss: () -> Void

    var currentVideo: Video? {
        playerState.currentVideo
    }

    var body: some View {
        Group {
            if let video = currentVideo, video.localFileURL != nil {
                SavedVideoTranscriptPanel(video: video, api: api,
                    translation: playerState.vm.russianTranscriptTranslation, onDismiss: onDismiss)
            } else {
                PlayerTranscriptPanel(
                    captions: playerState.vm.captionsManager,
                    videoTitle: currentVideo?.title ?? "Текущее видео",
                    onSeek: { playerState.vm.seek(to: $0) },
                    onRetry: { Task { await playerState.vm.retryTranscript() } },
                    onDismiss: onDismiss
                )
            }
        }
        .preferredColorScheme(settingsStore.settings.appearance.colorScheme)
    }
}

/// Стенограмма любого ролика поверх списка: играющего — вместе со звуком,
/// остальных — без запуска.
struct VideoTranscriptCover: View {
    let video: Video
    let onDismiss: () -> Void
    @Environment(PlayerStateStore.self) private var playerState
    @Environment(SettingsStore.self) private var store
    @Environment(\.innerTubeAPI) private var api

    var body: some View {
        if video.id == playerState.currentVideo?.id {
            CurrentPlaybackTranscriptPanel(onDismiss: onDismiss)
                .task(id: video.id) { await playerState.vm.loadCombatTranscriptIfNeeded() }
        } else {
            SavedVideoTranscriptPanel(video: video, api: api,
                                      translation: playerState.vm.russianTranscriptTranslation, onDismiss: onDismiss)
                .preferredColorScheme(store.settings.appearance.colorScheme)
        }
    }
}

@MainActor
struct SavedVideoTranscriptPanel: View {
    let video: Video
    let api: InnerTubeAPI
    let onDismiss: () -> Void
    @State private var transcript: SavedTranscriptModel
    @State private var retryID = 0

    init(video: Video, api: InnerTubeAPI, translation: RussianTranscriptTranslationService,
         onDismiss: @escaping () -> Void) {
        self.video = video
        self.api = api
        self.onDismiss = onDismiss
        _transcript = State(initialValue: SavedTranscriptModel(translation: translation))
    }

    var body: some View {
        PlayerTranscriptPanel(captions: transcript.captions, videoTitle: video.title,
                              onSeek: { _ in }, onRetry: {
                                  CaptionSource.shared.allowOnce()
                                  retryID += 1
                              }, onDismiss: onDismiss)
            .task(id: retryID) { await transcript.load(video, api: api) }
            .onDisappear { transcript.captions.reset() }
    }
}
#endif
