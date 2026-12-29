import NetworkExtension
import UIKit

/// iPhone входит в сеть Wi-Fi, которую открыл телефон Android ради больших файлов: роутер может не пускать их друг к другу.
/// Если подпись приложения позволяет, система спросит одной кнопкой. Иначе сеть в «Настройках» выбирает человек, а пароль
/// уже скопирован; войдя однажды, iPhone её помнит.
@MainActor
final class PhoneGuest {
    struct Refusal: LocalizedError {
        let errorDescription: String?
    }

    private static let patience = Duration.seconds(180)

    private var alert: UIAlertController?
    private var isWaiting = false

    func join(_ name: String, _ secret: String, _ isIn: @escaping () async -> Bool) async throws {
        if await isIn() { return }
        // Пока человек в «Настройках», приложению нужно ещё немного времени.
        let work = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(work) }
        let isManual = await !enter(name, secret)
        if isManual {
            UIPasteboard.general.string = secret
            ask(name)
        }
        isWaiting = true
        defer { stop() }
        let end = ContinuousClock.now + (isManual ? Self.patience : .seconds(30))
        while isWaiting, ContinuousClock.now < end {
            if await isIn() { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw Refusal(errorDescription: "iPhone не вошёл в сеть телефона")
    }

    /// `false` — подпись не позволяет или человек отказал системе.
    private func enter(_ name: String, _ secret: String) async -> Bool {
        let wish = NEHotspotConfiguration(ssid: name, passphrase: secret, isWEP: false)
        do {
            try await NEHotspotConfigurationManager.shared.apply(wish)
            return true
        } catch {
            return (error as NSError).code == NEHotspotConfigurationError.alreadyAssociated.rawValue
        }
    }

    private func ask(_ name: String) {
        CourierBridge.shared?.chime("ask")
        let alert = UIAlertController(
            title: "Быстрая передача по Wi-Fi",
            message: "Откройте «Настройки» → Wi-Fi и выберите сеть «\(name)». Пароль уже скопирован, его нужно только вставить. Потом вернитесь сюда: файлы пойдут сами, а после них iPhone вернётся в свою сеть.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Медленно, по Bluetooth", style: .cancel) { [weak self] _ in
            self?.alert = nil
            self?.isWaiting = false
        })
        SystemSheets.top?.present(alert, animated: true)
        self.alert = alert
    }

    private func stop() {
        isWaiting = false
        alert?.dismiss(animated: true)
        alert = nil
    }
}
