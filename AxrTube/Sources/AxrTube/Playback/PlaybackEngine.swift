import AVFoundation
import Observation

/// Куда смена качества ставит собранный элемент.
@MainActor
protocol PlaybackItemHost: AnyObject {
    var player: AVPlayer { get }
    func install(_ item: AVPlayerItem?)
}

/// Что происходит с выбранным роликом. Состояние одно, поэтому «играет» и
/// «ошибка» или крутилка поверх ошибки невозможны.
enum PlaybackState {
    case idle
    /// Источник ещё не готов. `started`: команда Play уже отдана.
    case preparing(started: Bool)
    case playing
    case paused
    case failed(Error)
}

/// Единственный владелец AVPlayer. Элемент меняется только здесь
/// (следит `Tools/check_architecture.py`), а работа привязана к `session`.
@MainActor
@Observable
final class PlaybackEngine: PlaybackItemHost {
    @ObservationIgnored nonisolated let player = AVPlayer()
    @ObservationIgnored private(set) var session = PlaybackSession(number: 0)
    private(set) var state = PlaybackState.idle {
        didSet { onChange?(oldValue, state) }
    }
    @ObservationIgnored var onChange: (@MainActor (PlaybackState, PlaybackState) -> Void)?

    /// Завершает прежнюю сессию вместе с её задачами и начинает новую.
    @discardableResult
    func beginSession() -> PlaybackSession {
        session.end()
        session = PlaybackSession(number: session.number &+ 1)
        return session
    }

    func install(_ item: AVPlayerItem?) {
        player.replaceCurrentItem(with: item)
    }

    /// Пересобирает звуковой тракт: тот же элемент надо сначала снять.
    func reinstall(_ item: AVPlayerItem) {
        player.replaceCurrentItem(with: nil)
        player.replaceCurrentItem(with: item)
    }

    // MARK: - Состояние

    /// Началась подготовка источника; прежняя ошибка больше не показывается.
    func prepare() {
        if case .preparing = state { return }
        state = .preparing(started: state.isPlaying)
    }

    /// Крутилка больше не нужна: элемент готов либо подготовку бросили.
    func finishPreparing() {
        guard case .preparing(let started) = state else { return }
        state = started ? .playing : .paused
    }

    /// `immediately`: не ждать, пока AVPlayer накопит запас. С приёмником нельзя.
    func start(rate: Float, immediately: Bool) {
        if immediately { player.playImmediately(atRate: rate) } else { player.rate = rate }
        noteAdvancing()
    }

    func pause() {
        player.pause()
        noteStopped()
    }

    func stop() {
        player.pause()
        state = .idle
    }

    func fail(_ error: Error) {
        player.pause()
        state = .failed(error)
    }

    /// Плеер пошёл сам: команда была отдана не отсюда.
    func noteAdvancing() {
        if state.isPlaying { return }
        if case .preparing = state { state = .preparing(started: true) } else { state = .playing }
    }

    /// Плеер остановился сам; новая команда ему не нужна.
    func noteStopped() {
        switch state {
        case .playing: state = .paused
        case .preparing(started: true): state = .preparing(started: false)
        case .idle, .preparing, .paused, .failed: break
        }
    }
}

extension PlaybackState {
    var isPlaying: Bool {
        switch self {
        case .playing, .preparing(started: true): true
        case .idle, .preparing, .paused, .failed: false
        }
    }

    /// Для журнала.
    var name: String {
        switch self {
        case .idle: "пусто"
        case .preparing(let started): started ? "открывается" : "открывается на паузе"
        case .playing: "играет"
        case .paused: "пауза"
        case .failed: "ошибка"
        }
    }

    var isPreparing: Bool { if case .preparing = self { true } else { false } }
    var error: Error? { if case .failed(let error) = self { error } else { nil } }
}
