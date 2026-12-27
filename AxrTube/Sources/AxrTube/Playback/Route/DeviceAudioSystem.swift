#if canImport(UIKit)
import AVFoundation
import UIKit
import AxrTubeCore

private let sessionLog = AppLog(category: "AudioSession")

/// `AVAudioSession` приложения: настройка, включение и перевод уведомлений
/// в `AudioSystemEvent`. Решений здесь нет, они в `RouteController`.
@MainActor
final class DeviceAudioSystem: AudioSystem {
    var onEvent: (@MainActor (AudioSystemEvent) -> Void)?
    nonisolated(unsafe) private var observers: [any NSObjectProtocol] = []

    private var session: AVAudioSession { .sharedInstance() }

    var airPlayPort: String? { session.currentRoute.outputs.first { $0.portType == .airPlay }?.uid }
    /// Имя телевизора или колонки, как его видит человек.
    static var receiverName: String? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }?.portName
    }
    var hasOutput: Bool { !session.currentRoute.outputs.isEmpty }
    var usesDefaultRouteSharing: Bool { session.routeSharingPolicy == .default }
    var usesIndependentRouteSharing: Bool { session.routeSharingPolicy == .independent }
    var otherAudioWantsSilence: Bool { session.secondaryAudioShouldBeSilencedHint }
    var appIsActive: Bool { UIApplication.shared.applicationState == .active }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func configure(reason: String) -> Bool { Self.configure(reason: reason) }
    func activate(reason: String, mixing: Bool) -> Bool { Self.activate(reason: reason, mixing: mixing) }

    /// Освобождает звук, чтобы звонок или диктовка не боролись с нами.
    func deactivate(reason: String) {
        Self.attempt("deactivate", reason) { try $0.setActive(false, options: .notifyOthersOnDeactivation) }
    }

    func applyMixing(_ mixing: Bool) {
        guard session.category == .playback, session.mode == .spokenAudio, usesDefaultRouteSharing,
              session.categoryOptions.contains(.mixWithOthers) != mixing else { return }
        var options = session.categoryOptions
        if mixing { options.insert(.mixWithOthers) } else { options.remove(.mixWithOthers) }
        Self.attempt("mixing", mixing ? "on" : "off") {
            try $0.setCategory(.playback, mode: .spokenAudio, options: options)
        }
    }

    func beginBackgroundTime(onExpiry: @escaping @MainActor () -> Void) -> Int? {
        let id = UIApplication.shared.beginBackgroundTask(withName: "AxrTube audio interruption recovery") {
            Task { @MainActor in onExpiry() }
        }
        return id == .invalid ? nil : id.rawValue
    }

    func endBackgroundTime(_ id: Int) {
        UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: id))
    }

    // MARK: - Настройка сессии

    /// Категорию мог сбросить перезапуск медиаслужб или другое приложение.
    /// `spokenAudio`: короткие объявления ставят нас на паузу, а не приглушают.
    @discardableResult
    nonisolated static func configure(reason: String, mixing: Bool = false) -> Bool {
        attempt("configure", reason) { session in
            let isDefault = session.routeSharingPolicy == .default
            let mixes = session.categoryOptions.contains(.mixWithOthers)
            let isSet = session.category == .playback && session.mode == .spokenAudio
            if mixing, isDefault {
                if !isSet || !mixes {
                    try session.setCategory(.playback, mode: .spokenAudio, options: .mixWithOthers)
                }
            } else if !isSet || (isDefault && mixes) {
                try session.setCategory(.playback, mode: .spokenAudio)
            }
        }
    }

    /// После блокировки сессия бывает неактивна, хотя AVPlayer принимает скорость:
    /// время идёт, а звука нет. Поэтому включаем её перед каждым пуском.
    @discardableResult
    nonisolated static func activate(reason: String, mixing: Bool = false) -> Bool {
        guard configure(reason: reason, mixing: mixing) else { return false }
        return attempt("activate", reason) { try $0.setActive(true) }
    }

    @discardableResult
    nonisolated private static func attempt(
        _ action: String, _ reason: String, _ body: (AVAudioSession) throws -> Void
    ) -> Bool {
        do {
            try body(.sharedInstance())
            AudioDiagnostics.shared.record(event: "session.\(action).success", decision: reason)
            sessionLog.notice("[audioSession] \(action) for \(reason)")
            return true
        } catch {
            AudioDiagnostics.shared.record(event: "session.\(action).failure", decision: reason, error: error)
            sessionLog.error("[audioSession] \(action) failed for \(reason): \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Уведомления

    func startObserving() {
        guard observers.isEmpty else { return }
        observe(AVAudioSession.interruptionNotification, Self.interruption)
        observe(AVAudioSession.silenceSecondaryAudioHintNotification, Self.silenceHint)
        observe(AVAudioSession.routeChangeNotification, Self.routeChange)
        observe(AVAudioSession.mediaServicesWereLostNotification) { _ in .mediaServicesLost }
        observe(AVAudioSession.mediaServicesWereResetNotification) { _ in .mediaServicesReset }
    }

    private func observe(_ name: Notification.Name,
                         _ translate: @escaping @Sendable (Notification) -> AudioSystemEvent?) {
        observers.append(NotificationCenter.default.addObserver(
            forName: name, object: session, queue: .main
        ) { [weak self] notification in
            guard let event = translate(notification) else { return }
            Task { @MainActor [weak self] in self?.onEvent?(event) }
        })
    }

    nonisolated private static func interruption(_ notification: Notification) -> AudioSystemEvent? {
        let info = notification.userInfo
        guard let raw = info?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return nil }
        let options = info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        let reason = info?[AVAudioSessionInterruptionReasonKey] as? UInt
        AudioDiagnostics.shared.record(
            event: "interruption.notification", decision: type == .began ? "began" : "ended",
            interruptionType: raw, interruptionOptions: options, interruptionReason: reason,
            interruptionWasSuspended: (info?[AVAudioSessionInterruptionWasSuspendedKey] as? NSNumber)?.boolValue ?? false
        )
        switch type {
        case .began:
            return .interruptionBegan(
                routeDisconnected: reason == AVAudioSession.InterruptionReason.routeDisconnected.rawValue)
        case .ended:
            return .interruptionEnded(
                shouldResume: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume))
        @unknown default:
            return nil
        }
    }

    nonisolated private static func silenceHint(_ notification: Notification) -> AudioSystemEvent? {
        guard let raw = notification.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt else { return nil }
        switch AVAudioSession.SilenceSecondaryAudioHintType(rawValue: raw) {
        case .begin: return .silenceHintBegan
        case .end: return .silenceHintEnded
        default: return nil
        }
    }

    nonisolated private static func routeChange(_ notification: Notification) -> AudioSystemEvent? {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return nil }
        let previous = notification.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
        let kind: RouteChange.Kind = switch reason {
        case .newDeviceAvailable: .deviceAdded
        case .oldDeviceUnavailable: .deviceLost
        case .noSuitableRouteForCategory: .noSuitableRoute
        case .wakeFromSleep: .wake
        case .routeConfigurationChange: .configuration
        default: .other
        }
        AudioDiagnostics.shared.record(event: "route.change", decision: "reason=\(raw)")
        return .routeChanged(RouteChange(
            kind: kind, previousAirPlayPort: previous?.outputs.first { $0.portType == .airPlay }?.uid))
    }
}
#endif
