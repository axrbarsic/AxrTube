import AVFoundation
#if canImport(UIKit)
import UIKit
#endif
import AxrTubeCore

private let playerLog = AppLog(category: "Player")

/// Восстановление звука после обрыва: сколько ждать и когда сдаться.
enum CombatRetryPolicy {
    static let maximumAttempts = 8
    /// Столько секунд ровной игры обнуляют счётчик неудач.
    static let healthyInterval: TimeInterval = 60

    static func delay(attempt: Int) -> TimeInterval { min(30, pow(2, Double(max(0, attempt - 1)))) }

    /// Без сети попытки не тратятся: ожидание не ограничено.
    static func shouldGiveUp(attempt: Int) -> Bool { attempt > maximumAttempts }
}

@MainActor
final class CombatRecoveryState {
    fileprivate(set) var task: Task<Void, Never>?
    fileprivate(set) var attempts = 0
    fileprivate var lastFailure = Date.distantPast
    #if canImport(UIKit)
    var background: UIBackgroundTaskIdentifier = .invalid
    #endif

    func cancel() {
        task?.cancel()
        task = nil
        endBackground()
    }

    func reset() { cancel(); attempts = 0 }

    fileprivate func beginBackground() {
        #if canImport(UIKit)
        guard background == .invalid else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "AxrTube combat recovery") { [weak self] in
            Task { @MainActor in self?.endBackground() }
        }
        #endif
    }

    fileprivate func endBackground() {
        #if canImport(UIKit)
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
        #endif
    }
}

extension PlaybackViewModel {
    /// Вызывается вместо снятия ролика с воспроизведения. `false` — обычная обработка.
    func recoverCombatItem(_ item: AVPlayerItem) -> Bool {
        guard settings.policy.keepsSource, player.currentItem === item, currentVideo != nil,
              (item.asset as? AVURLAsset)?.url.isFileURL != true else { return false }
        if let reason = item.error as NSError? { playerLog.notice("[combat] звук оборвался: \(reason.domain) \(reason.code)") }
        scheduleCombatRecovery()
        return true
    }

    /// Пересобирает звук с той же секунды. Намеренную паузу не снимает:
    /// `requestPlaybackStart` проверяет желание пользователя сам.
    func scheduleCombatRecovery() {
        guard settings.policy.keepsSource, let video = currentVideo, combatRecovery.task == nil else { return }
        let state = combatRecovery
        if Date().timeIntervalSince(state.lastFailure) > CombatRetryPolicy.healthyInterval { state.attempts = 0 }
        state.lastFailure = Date()
        state.attempts += 1
        let attempt = state.attempts
        let position = pendingSeekTarget ?? savedPositionToRestore ?? currentTime
        guard !CombatRetryPolicy.shouldGiveUp(attempt: attempt) else {
            detachCombatItem()
            savedPositionToRestore = position
            failCombatAudio()
            return
        }
        playerLog.notice("[combat] recovery #\(attempt) at \(Int(position))s")
        let session = session
        engine.prepare()
        engine.noteStopped()
        state.beginBackground()
        state.task = session.run { [weak self] in
            defer { if !Task.isCancelled { state.endBackground() } }
            try await session.sleep(.seconds(CombatRetryPolicy.delay(attempt: attempt)))
            while !NetworkPathObserver.shared.isAvailable {
                self?.retryStatusMessage = "Ждём сеть…"
                try await session.sleep(.seconds(1))
            }
            guard let self else { return }
            self.retryStatusMessage = nil
            let target = self.pendingSeekTarget ?? position
            self.detachCombatItem()
            self.savedPositionToRestore = target > 0 ? target : nil
            // Освобождаем место до загрузки: её неудача ставит следующую попытку.
            state.task = nil
            session.run { [weak self] in try await self?.loadCombatAudio(video, session: session) }
        }
    }

    private func detachCombatItem() {
        cancelStallRecovery()
        detachItemLifecycle()
        playbackSeekDeadlineTask?.cancel()
        playbackSeekDeadlineTask = nil
        pendingSeekTarget = nil
        seekSequence &+= 1
        endStreamCacheSession()
        engine.install(nil)
    }

    /// Возврат на экран или кнопка Play после исчерпанных попыток.
    /// `true` — плеер пуст, и дальше его ведёт восстановление.
    func resumeCombatIfIdle(userInitiated: Bool) -> Bool {
        guard settings.policy.keepsSource, player.currentItem == nil, currentVideo != nil, parkedVideoId == nil,
              isLoading || error != nil else { return false }
        if userInitiated { _ = route.interruption.userRequestedPlay() }
        guard error != nil, userInitiated || route.allowsPlayback else { return true }
        combatRecovery.reset()
        scheduleCombatRecovery()
        return true
    }
}
