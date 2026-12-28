import UIKit

/// iPhone входит в сеть, которую открыл сам телевизор: роутер может не пускать их друг к другу. Войти туда сам iPhone
/// позволяет только приложениям с платной подписью, поэтому в «Настройках» сеть выбирает человек, а пароль уже скопирован.
@MainActor
final class TvGuest {
    struct Refusal: Error {
        let text: String
    }

    private static let patience = Duration.seconds(180)

    private var alert: UIAlertController?
    private var isWaiting = false

    /// Ждёт, пока телефон окажется в сети телевизора. В ответе адрес телевизора в ней.
    func join(_ name: String, _ secret: String) async throws -> String {
        guard !name.isEmpty else { throw Refusal(text: "Телевизор не открыл прямую связь") }
        if let host = Self.host() { return host }
        stop()
        UIPasteboard.general.string = secret
        ask(name)
        isWaiting = true
        defer { stop() }
        let end = ContinuousClock.now + Self.patience
        while isWaiting, ContinuousClock.now < end {
            if let host = Self.host() { return host }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw Refusal(text: isWaiting ? "iPhone так и не вошёл в сеть телевизора" : "Без сети телевизора фильм туда не передать")
    }

    func stop() {
        isWaiting = false
        alert?.dismiss(animated: true)
        alert = nil
    }

    private func ask(_ name: String) {
        let alert = UIAlertController(
            title: "Подключите iPhone к телевизору",
            message: "Настройки → Wi-Fi → «\(name)». Пароль уже скопирован, его нужно только вставить. Потом вернитесь сюда: фильм пойдёт сам. После фильма верните свою сеть Wi-Fi.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { [weak self] _ in
            self?.alert = nil
            self?.isWaiting = false
        })
        SystemSheets.top?.present(alert, animated: true)
        self.alert = alert
    }

    /// Сеть Wi-Fi Direct у всех телевизоров Android одна и та же, и хозяин в ней всегда первый.
    private static func host() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let one = next?.pointee {
            next = one.ifa_next
            guard let place = one.ifa_addr, place.pointee.sa_family == UInt8(AF_INET), String(cString: one.ifa_name) == "en0" else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(place, socklen_t(place.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST)
            if String(cString: text).hasPrefix("192.168.49.") { return "192.168.49.1" }
        }
        return nil
    }
}
