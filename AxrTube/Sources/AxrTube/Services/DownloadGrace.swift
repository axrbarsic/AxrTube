#if os(iOS)
import AxrTubeCore
import UIKit

/// Приложение свернули посреди загрузки: просим у iPhone ещё немного времени, обычно около половины минуты.
/// Дальше загрузка замирает и продолжается с того же места.
@MainActor
public final class DownloadGrace {
    public static let shared = DownloadGrace()

    private var id = UIBackgroundTaskIdentifier.invalid
    private var watch: Task<Void, Never>?

    public func begin() {
        guard id == .invalid, DownloadActivity.shared.now.running > 0 else { return }
        id = UIApplication.shared.beginBackgroundTask(withName: "AxrTube downloads") { MainActor.assumeIsolated { self.end() } }
        guard id != .invalid else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled, DownloadActivity.shared.now.running > 0 { try? await Task.sleep(for: .seconds(1)) }
            self?.end()
        }
    }

    public func end() {
        watch?.cancel()
        watch = nil
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif
