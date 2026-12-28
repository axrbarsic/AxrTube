import Foundation
import AxrTubeCore
#if canImport(UIKit)
import UIKit
#endif

private let log = AppLog(category: "Player")

// MARK: - Что сопровождает смену состояния

extension PlaybackViewModel {
    func playbackStateChanged(from old: PlaybackState, to new: PlaybackState) {
        if !new.isPreparing { retryStatusMessage = nil }
        if old.name != new.name { log.notice("[state] \(old.name) → \(new.name) на \(Int(currentTime)) с") }
        promises.changed(to: new)
        promises.follow(self)
        #if canImport(UIKit)
        // Экран не гаснет, пока играет или открывается ролик, а на паузе гаснет как обычно.
        let keepsAwake = ScreenWake.isAlways || new.isPlaying || new.isPreparing
        if UIApplication.shared.isIdleTimerDisabled != keepsAwake {
            UIApplication.shared.isIdleTimerDisabled = keepsAwake
        }
        #endif
        if let error = new.error { report(error) }
    }

    private func report(_ error: Error) {
        let system = error as NSError
        log.error("""
        [failure] \(system.domain) \(system.code) на \(Int(currentTime)) с, ролик \(currentVideo?.id ?? "—"), \
        источник \(PlaybackURLDiagnostics.safeSummary(startup.address)): \(error.localizedDescription)
        """)
    }
}
