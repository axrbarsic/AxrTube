import Courier
#if os(macOS)
import Cocoa
import FlutterMacOS
#else
import Flutter
import UIKit
#endif

/// Файлы и папки между своими устройствами: команды экрана курьеру и новости обратно. Общее для iPhone и Mac.
@MainActor
final class CourierBridge {
    static private(set) var shared: CourierBridge?
    /// Присланное из других приложений раньше, чем открылся экран.
    private static var early: [URL] = []

    /// Окна выбора и показ принятого у каждой системы свои.
    struct System {
        /// «files», «folder» или «photos». Копии, сделанные ради отправки, помечены.
        var pick: (_ what: String, _ done: @escaping (_ chosen: [URL], _ isCopy: Bool) -> Void) -> Void
        var show: (_ places: [URL]) -> Void
        /// Открыть сам файл.
        var open: (_ file: URL) -> Void
        /// Идёт передача: не засыпать.
        var work: (_ parcel: Parcel?) -> Void
        /// Короткий сигнал поверх всего, что играет.
        var chime: (_ sound: URL) -> Void
        /// Войти в сеть Wi-Fi телефона Android; `nil` — это устройство не умеет.
        var join: ((_ name: String, _ secret: String, _ isIn: @escaping () async -> Bool) async throws -> Void)?
    }

    private let target: URL, courier: Courier, news: NewsStream, system: System
    private var tray: [URL] = [], isCopy = false
    private var arrived: String?
    private var isDue = false

    init(_ messenger: any FlutterBinaryMessenger, _ news: NewsStream, name: String, home: URL, target: URL, _ system: System) {
        (self.news, self.system, self.target) = (news, system, target)
        courier = Courier(home: home, target: target, name: name, hasAir: true, join: system.join)
        Self.shared = self
        news.onListen = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.say() } } }
        courier.onChange = { [weak self] in self?.sayLater() }
        courier.onArrival = { [weak self] parcel in
            self?.arrived = parcel.title
            self?.sayLater()
        }
        FlutterMethodChannel(name: "axrtube/parcels", binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated { result(self?.obey(call)) }
        }
        if !Self.early.isEmpty { offer(Self.early); Self.early = [] }
    }

    /// Человек выбрал, что отправить; куда — спросит экран.
    static func offer(_ urls: [URL]) {
        if let shared { shared.offer(urls) } else { early += urls }
    }

    private func offer(_ urls: [URL], isCopy: Bool = false) {
        guard !urls.isEmpty else { return }
        dropTray()
        (tray, self.isCopy) = (urls, isCopy)
        // Право прочесть выбранное держим, пока человек решает.
        urls.forEach { _ = $0.startAccessingSecurityScopedResource() }
        say()
    }

    private func dropTray(isSent: Bool = false) {
        tray.forEach { $0.stopAccessingSecurityScopedResource() }
        if isCopy, !isSent { tray.forEach { try? FileManager.default.removeItem(at: $0) } }
        (tray, isCopy) = ([], false)
    }

    private func obey(_ call: FlutterMethodCall) -> Any? {
        let text = call.arguments as? String
        switch call.method {
        case "start": courier.start(word: text)
        case "wake": courier.wake()
        case "pick": system.pick(text ?? "files") { [weak self] in self?.offer($0, isCopy: $1) }
        case "clear": dropTray(); say()
        case "send":
            guard let peer = courier.peers.first(where: { $0.id == text }) else {
                return FlutterError(code: "send", message: "Этого устройства уже нет рядом", details: nil)
            }
            do {
                try courier.send(tray, to: peer, isCopy: isCopy)
            } catch {
                return FlutterError(code: "send", message: "Файл не открылся: \(error.localizedDescription)", details: nil)
            }
            dropTray(isSent: true)
            say()
        case "answer": courier.answer(call.arguments as? Bool ?? false)
        case "retry": courier.retry(text ?? "")
        case "forget": courier.forget(text ?? "")
        case "chime": chime(text ?? "")
        case "show", "open":
            let places = courier.places(text ?? "")
            guard let first = places.first else { return FlutterError(code: "show", message: "Этого файла здесь больше нет", details: nil) }
            call.method == "open" && places.count == 1 ? system.open(first) : system.show(places)
        case "folder": system.show([target])
        default: return FlutterMethodNotImplemented
        }
        return nil
    }

    /// «ask» или «done».
    func chime(_ name: String) { system.chime(Self.sound(name)) }

    /// Звуки лежат среди файлов Flutter, общие с Android; на Mac у этой папки другое место.
    private static func sound(_ name: String) -> URL {
        let home = Bundle.main.privateFrameworksURL!.appending(path: "App.framework")
        return ["flutter_assets", "Resources/flutter_assets"].map { home.appending(path: "\($0)/assets/sounds/parcel-\(name).wav") }
            .first { FileManager.default.fileExists(atPath: $0.path) } ?? home
    }

    // MARK: Новости

    /// Чаще пяти раз в секунду глазу незачем.
    private func sayLater() {
        guard !isDue else { return }
        isDue = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            isDue = false
            say()
        }
    }

    private func say() {
        system.work(courier.parcels.first { $0.stage == .moving })
        var state: [String: Any] = [
            "peers": courier.peers.map { ["id": $0.id, "name": $0.name] },
            "tray": tray.map(\.lastPathComponent),
            "parcels": courier.parcels.map { one in
                var about: [String: Any] = [
                    "id": one.id, "mine": one.isMine, "peer": one.peerName, "title": one.title, "files": one.files,
                    "size": one.size, "done": one.done, "stage": one.stage.rawValue,
                ]
                about["problem"] = one.problem
                if !one.isMine, one.stage == .done, one.places.count == 1 { about["path"] = courier.places(one.id).first?.path }
                return about
            },
        ]
        if tray.count == 1 { state["path"] = tray[0].path }
        state["question"] = courier.question?.peer.name
        state["problem"] = courier.problem
        state["air"] = courier.airStep
        state["arrived"] = arrived
        arrived = nil
        news.say(state)
    }
}
