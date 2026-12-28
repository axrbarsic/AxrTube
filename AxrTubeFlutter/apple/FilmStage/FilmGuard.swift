import Foundation
#if os(iOS)
import AVFoundation
import UIKit

/// Кому нужен горящий экран. Гаснет, когда не нужен никому.
@MainActor
public enum ScreenHold {
    private static var reasons: Set<String> = []

    public static func set(_ reason: String, _ isNeeded: Bool) {
        if isNeeded { reasons.insert(reason) } else { reasons.remove(reason) }
        UIApplication.shared.isIdleTimerDisabled = !reasons.isEmpty
    }

    /// VLC при каждой паузе и остановке сам разрешает экрану гаснуть. Кому экран нужен, тем возвращаем.
    static func renew() {
        if !reasons.isEmpty, !UIApplication.shared.isIdleTimerDisabled { UIApplication.shared.isIdleTimerDisabled = true }
    }
}

/// Всё, что фильму нужно от iPhone: звук в тишине и на заблокированном экране, горящий экран, звонки и наушники.
@MainActor
final class FilmGuard {
    /// Система просит замолчать или разрешает продолжить.
    var onWish: ((_ isPlaying: Bool) -> Void)?
    /// Приложение свернули или вернули: рисовать за экраном iPhone не даёт.
    var onSight: ((_ isSeen: Bool) -> Void)?

    private var isHeld = false, wasPlaying = false
    private var watch: [any NSObjectProtocol] = []

    init() {
        on(AVAudioSession.interruptionNotification) { [weak self] about in self?.interrupted(about) }
        on(AVAudioSession.routeChangeNotification) { [weak self] about in
            // Вынули наушники: на всю комнату фильм не заговорит.
            let reason = (about[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            if let self, reason == .oldDeviceUnavailable, isHeld { onWish?(false) }
        }
        on(UIApplication.didEnterBackgroundNotification) { [weak self] _ in self?.onSight?(false) }
        on(UIApplication.willEnterForegroundNotification) { [weak self] _ in self?.onSight?(true) }
    }

    func hold(_ isNeeded: Bool) {
        ScreenHold.set("film", isNeeded)
        if isNeeded {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playback || session.mode != .moviePlayback {
                try? session.setCategory(.playback, mode: .moviePlayback)
            }
            try? session.setActive(true)
        }
        isHeld = isNeeded
    }

    private func interrupted(_ about: [AnyHashable: Any]) {
        switch (about[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) {
        case .began:
            wasPlaying = isHeld
            if isHeld { onWish?(false) }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: about[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if wasPlaying, options.contains(.shouldResume) { onWish?(true) }
            wasPlaying = false
        default: break
        }
    }

    private func on(_ name: Notification.Name, _ work: @escaping @MainActor ([AnyHashable: Any]) -> Void) {
        watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { news in
            let about = news.userInfo ?? [:]
            MainActor.assumeIsolated { work(about) }
        })
    }
}
#else

@MainActor
enum ScreenHold {
    static func renew() {}
}

/// На Mac достаточно не гасить экран, пока идёт фильм.
@MainActor
final class FilmGuard {
    var onWish: ((_ isPlaying: Bool) -> Void)?
    var onSight: ((_ isSeen: Bool) -> Void)?
    private var activity: (any NSObjectProtocol)?

    func hold(_ isNeeded: Bool) {
        if isNeeded, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Идёт фильм")
        } else if !isNeeded, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }
}
#endif
