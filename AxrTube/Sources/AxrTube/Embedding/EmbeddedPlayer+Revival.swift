#if os(iOS) || os(macOS)
import AVFoundation
import AxrTubeCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

private let log = AppLog(category: "Player")

/// За долгую паузу iOS отбирает порт у сервера, который отдаёт плееру звук из кэша. Без этих мер
/// ролик после ночи отвечал бы «не удалось подключиться к серверу».
extension EmbeddedPlayer {
    #if os(iOS)
    private static let returned = UIApplication.didBecomeActiveNotification
    #else
    private static let returned = NSApplication.didBecomeActiveNotification
    #endif

    /// Приложение снова на экране: сервер проверяется до того, как нажмут «Пуск».
    func watchReturn() {
        Task { [weak self] in
            let returns = NotificationCenter.default.notifications(named: Self.returned).map { _ in }
            for await _ in returns {
                guard let self else { return }
                checkServer()
            }
        }
    }

    private func checkServer() {
        guard opening == nil, isLocal else { return }
        if route.allowsPlayback { route.reviveLocalServer() } else { Task { await HLSCachingProxy.shared.ensureServerAlive() } }
        refreshLockScreen()
        report()
    }

    private var isLocal: Bool { (player.currentItem?.asset as? AVURLAsset)?.url.host == "127.0.0.1" }

    /// Пропала связь со своим же сервером: открыть заново с того же места. Один раз подряд, дальше решает человек.
    func revive(after error: any Error, at place: TimeInterval, plays: Bool) -> Bool {
        guard let source, isLocal, Self.isLostServer(error), Date().timeIntervalSince(revived) > 15 else { return false }
        revived = Date()
        log.notice("[embedded] \(source.id): сервер кэша пропал, открываю заново")
        load(source, at: place, plays: plays)
        return true
    }

    /// AVFoundation прячет настоящую причину внутрь своей ошибки.
    private static func isLostServer(_ error: any Error) -> Bool {
        var next: NSError? = error as NSError
        while let reason = next {
            if reason.domain == NSURLErrorDomain,
               [NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost].contains(reason.code) { return true }
            next = reason.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
#endif
