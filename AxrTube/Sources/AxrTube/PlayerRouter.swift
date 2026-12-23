#if os(iOS)
import Observation
import AxrTubeCore

/// Единственный способ начать воспроизведение: экраны, ссылки и «Поделиться» приходят сюда.
@MainActor
@Observable
public final class PlayerRouter {
    public let playbackLiveActivity: PlaybackLiveActivityController
    private let state: PlayerStateStore

    public init(playerState: PlayerStateStore, settingsStore: SettingsStore) {
        state = playerState
        playbackLiveActivity = PlaybackLiveActivityController(settingsStore: settingsStore)
    }

    /// Страница ролика. Сохранённый на телефоне ролик открывается так же.
    public func open(video: Video) { state.play(video: video) }
    /// Прямо в карточке ленты.
    public func playInline(video: Video) { state.playInline(video: video) }
    /// Только звук, без страницы ролика.
    public func playAudio(video: Video) { state.playAudio(video: video) }
    /// Страница ролика с картинкой, даже если включён «Только звук».
    public func openWithVideo(video: Video) { state.playVideo(video: video) }
    public func closePlayback() { state.stop() }
}
#endif
