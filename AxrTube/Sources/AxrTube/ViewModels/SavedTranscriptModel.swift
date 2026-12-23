#if os(iOS)
import Observation
import AxrTubeCore

/// Стенограмма сохранённого ролика: сначала готовая с диска, затем из сети.
@MainActor
@Observable
final class SavedTranscriptModel {
    let captions: CaptionsManager
    private let service: TranscriptBookService

    init(translation: RussianTranscriptTranslationService) {
        let service = TranscriptBookService()
        self.service = service
        captions = CaptionsManager(
            russianTranscriptLoader: { request, progress in
                try await translation.translate(request: request, progress: progress)
            },
            transcriptBookLoader: { request in try await service.prepare(request) }
        )
    }

    func load(_ video: Video, api: InnerTubeAPI) async {
        let identity = captions.beginPlaybackItem(video.id, bookMetadata: TranscriptBookMetadata(
            videoID: video.id, title: video.title, channelTitle: video.channelTitle,
            duration: video.duration
        ))
        if let cached = await service.cachedTranscript(videoID: video.id) {
            captions.restoreTranscript(cached, for: identity)
            return
        }
        do {
            let known = await CaptionShelf.shared.saved(video.id).map { [$0] }
            let tracks = if let known { known } else {
                await CaptionShelf.shared.keep(video.id, from: try await api.fetchAudioPlayerInfo(videoId: video.id).captionTracks)
            }
            try Task.checkCancellation()
            captions.applyAvailableCaptions(tracks, for: identity, preferredLanguage: "ru")
        } catch {
            if !Task.isCancelled { captions.failCaptionMetadata(for: identity) }
        }
    }
}
#endif
