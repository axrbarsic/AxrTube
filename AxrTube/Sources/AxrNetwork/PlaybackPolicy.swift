import Foundation
import os

/// Единственный ответ на вопрос «что сейчас можно качать и как играть».
/// Плеер берёт его из своих настроек, сетевой слой — из `current`.
public struct PlaybackPolicy: Equatable, Sendable {
    public let isCombat: Bool

    public init(isCombat: Bool) { self.isCombat = isCombat }

    public static let normal = PlaybackPolicy(isCombat: false)
    public static let combat = PlaybackPolicy(isCombat: true)

    /// Перечисление без `default`: новое назначение потребует явного решения.
    public func allows(_ purpose: TrafficPurpose) -> Bool {
        guard isCombat else { return true }
        return switch purpose {
        case .account, .streamAddress, .audio, .segments: true
        case .catalog, .recommendations, .comments, .transcript, .summary, .action, .link, .watchHistory, .requestedAudio, .thumbnail: true
        case .video, .artwork, .enrichment, .refresh, .preload, .download: false
        }
    }

    // MARK: Как играть

    public var allowsVideo: Bool { allows(.video) }
    /// Стенограмма и рекомендации запрашиваются, только когда понадобились.
    public var defersExtras: Bool { isCombat }
    /// При сбое ждём ту же дорожку, а не перебираем источники: перебор стоит трафика.
    public var keepsSource: Bool { isCombat }
    /// Сколько ждать первого звука, прежде чем признать запуск неудачным.
    public var startTimeout: Duration { .seconds(isCombat ? 60 : 15) }
    /// Раньше этого срока перезагрузка выбросила бы недокачанный сегмент.
    public var stallPatience: TimeInterval { isCombat ? 60 : 0 }

    // MARK: Действующая политика приложения

    private static let state = OSAllocatedUnfairLock(initialState: PlaybackPolicy.normal)

    /// Читается с любого потока; записывает только хранилище настроек.
    public static var current: PlaybackPolicy { state.withLock { $0 } }
    public static func apply(_ policy: PlaybackPolicy) { state.withLock { $0 = policy } }
}

extension AppSettings {
    public var policy: PlaybackPolicy { PlaybackPolicy(isCombat: combatMode) }
}
