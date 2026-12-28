#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore
#if os(iOS)
import UIKit
#endif

/// Чтобы свёрнутое приложение дожило до возвращения звука, а если не дожило — оставило след.
extension EmbeddedPlayer {
    /// Человек хочет слышать ролик, что бы ни было с сетью и чужим звуком.
    private var shouldSound: Bool {
        guard source != nil else { return false }
        return opening != nil && opensPlaying || route.interruption.userWantsPlayback
    }

    /// Зовётся из отчёта, то есть при каждой перемене и четыре раза в секунду.
    func survive() {
        let isWanted = shouldSound, isPlaying = player.timeControlStatus == .playing && opening == nil
        hold.set(isWanted && !isPlaying, why: silence)
        guard isWanted else {
            if breathed != nil { LastBreath.forget(); breathed = nil }
            return
        }
        // Диск трогаем раз в пятнадцать секунд или когда звук пропал либо вернулся.
        if let breathed, breathed.isPlaying == isPlaying, Date().timeIntervalSince(breathed.at) < 15 { return }
        let fresh = LastBreath(version: AppVersion.current, at: Date(), isPlaying: isPlaying, isOnScreen: route.audio.appIsActive,
                               silence: isPlaying ? "" : silence, memory: LastBreath.usedMemory)
        fresh.save()
        breathed = fresh
    }

    private var silence: String {
        if route.isInterrupted { return "звук забрало другое приложение" }
        if !NetworkPathObserver.shared.isAvailable { return "нет сети" }
        if problem != nil { return "поток оборвался" }
        if isEnded { return "ищется следующий ролик" }
        return opening != nil ? "ролик открывается" : "ждёт данных"
    }

    /// Закрыли сами: это не сбой.
    func watchFarewell() {
        #if os(iOS)
        farewell = NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            LastBreath.forget()
        }
        #endif
    }

    /// Как оборвался прошлый запуск: время в миллисекундах и что тогда было. `nil` — оборвался не на ролике.
    public static let lastFall: (at: Int, reason: String)? = {
        guard let breath = LastBreath.load(), let reason = breath.verdict(current: AppVersion.current) else { return nil }
        return (Int(breath.at.timeIntervalSince1970 * 1000), reason)
    }()
}
#endif
