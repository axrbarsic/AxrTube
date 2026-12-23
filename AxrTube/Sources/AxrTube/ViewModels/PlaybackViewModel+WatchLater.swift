import AxrTubeCore

extension PlaybackViewModel {
    func addToWatchLater(_ video: Video) async {
        do {
            try await api.addToWatchLater(videoId: video.id)
            toastMessage = "Сохранено в «Смотреть позже»"
        } catch {
            toastMessage = "Не удалось сохранить видео"
        }
    }
}
