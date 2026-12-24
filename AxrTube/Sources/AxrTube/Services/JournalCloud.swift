#if os(iOS)
import AxrTubeCore
import UIKit

/// Отправляет журнал в личный iCloud пользователя, чтобы его можно было разобрать, не беря iPhone в руки.
/// Без iCloud в подписи или на iPhone просто ничего не делает.
@MainActor
final class JournalCloud {
    static let shared = JournalCloud()
    static let settingKey = "axr.journal.cloud.enabled"

    private let log = AppLog(category: "Journal")
    private var sentAt: Date?
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    private var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true }

    /// Пока приложение живо, в том числе когда играет в фоне.
    func start() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                self?.send()
            }
        }
    }

    /// `isUrgent` — приложение уходит с экрана или пользователь отметил проблему.
    func send(isUrgent: Bool = false) {
        guard isEnabled, work == nil else { return }
        // На мобильной сети не чаще раза в час, даже если просят срочно.
        let gap: TimeInterval = NetworkPathObserver.shared.isMobile ? 3600 : isUrgent ? 60 : 15 * 60
        if let sentAt, Date().timeIntervalSince(sentAt) < gap { return }
        sentAt = Date()
        let model = UIDevice.current.model
        // Свёрнутому приложению нужно несколько секунд, чтобы дописать копию.
        let background = UIApplication.shared.beginBackgroundTask(withName: "AxrTube journal")
        work = Task { [log] in
            do {
                try await Self.copy(model)
            } catch { log.error("[journal] копия в iCloud не записана: \((error as NSError).code)") }
            UIApplication.shared.endBackgroundTask(background)
            work = nil
        }
    }

    /// Убирает копии из iCloud вместе с журналом.
    func clear() async {
        await work?.value
        await Self.erase(UIDevice.current.model)
        sentAt = nil
    }

    // Система просит искать папку iCloud не на главном потоке.
    @concurrent private static func copy(_ model: String) async throws {
        try mirror(model)?.update(Journal.shared.files())
    }

    @concurrent private static func erase(_ model: String) async { mirror(model)?.clear() }

    private nonisolated static func mirror(_ model: String) -> JournalMirror? {
        guard let source = Journal.shared.directory,
              let cloud = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return nil }
        return JournalMirror(from: source, to: cloud.appendingPathComponent("Documents/Journal/\(model)", isDirectory: true))
    }
}
#endif
