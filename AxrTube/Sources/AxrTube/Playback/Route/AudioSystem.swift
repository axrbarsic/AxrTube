import Foundation

/// Что система сообщила о звуке. Без типов AVAudioSession, поэтому
/// последовательности с настоящего iPhone повторяются в тестах на Mac.
enum AudioSystemEvent: Equatable, Sendable {
    /// Звонок, диктовка, другое приложение: звук у нас уже отняли.
    case interruptionBegan(routeDisconnected: Bool)
    case interruptionEnded(shouldResume: Bool)
    /// Чужое приложение просит тишины. Это просьба, а не прерывание.
    case silenceHintBegan
    case silenceHintEnded
    case routeChanged(RouteChange)
    case mediaServicesLost
    case mediaServicesReset
}

struct RouteChange: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case deviceAdded, deviceLost, noSuitableRoute, wake, configuration, other
    }

    var kind: Kind
    /// Приёмник AirPlay, который был выбран до перемены.
    var previousAirPlayPort: String?
}

/// Звуковая сессия, маршрут и фоновое время — всё, что `RouteController`
/// знает о системе.
@MainActor
protocol AudioSystem: AnyObject {
    var onEvent: (@MainActor (AudioSystemEvent) -> Void)? { get set }
    /// Идентификатор выбранного приёмника AirPlay. В журнал и на диск не пишется.
    var airPlayPort: String? { get }
    var hasOutput: Bool { get }
    var usesDefaultRouteSharing: Bool { get }
    var usesIndependentRouteSharing: Bool { get }
    var otherAudioWantsSilence: Bool { get }
    var appIsActive: Bool { get }

    func startObserving()
    func configure(reason: String) -> Bool
    func activate(reason: String, mixing: Bool) -> Bool
    func deactivate(reason: String)
    /// Меняет только признак смешивания уже настроенной сессии.
    func applyMixing(_ mixing: Bool)
    func beginBackgroundTime(onExpiry: @escaping @MainActor () -> Void) -> Int?
    func endBackgroundTime(_ id: Int)
}

/// macOS: звуковой сессии и прерываний нет.
@MainActor
final class DesktopAudioSystem: AudioSystem {
    var onEvent: (@MainActor (AudioSystemEvent) -> Void)?
    var airPlayPort: String? { nil }
    var hasOutput: Bool { true }
    var usesDefaultRouteSharing: Bool { true }
    var usesIndependentRouteSharing: Bool { false }
    var otherAudioWantsSilence: Bool { false }
    var appIsActive: Bool { true }

    func startObserving() {}
    func configure(reason: String) -> Bool { true }
    func activate(reason: String, mixing: Bool) -> Bool { true }
    func deactivate(reason: String) {}
    func applyMixing(_ mixing: Bool) {}
    func beginBackgroundTime(onExpiry: @escaping @MainActor () -> Void) -> Int? { nil }
    func endBackgroundTime(_ id: Int) {}
}
