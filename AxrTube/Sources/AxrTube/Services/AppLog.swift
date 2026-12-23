import AxrTubeCore
import os

/// Журнал приложения. Он остаётся на устройстве и никуда не отправляется.
struct AppLog: Sendable {
    private let log: Logger

    init(category: String) { log = Logger(subsystem: appSubsystem, category: category) }

    func debug(_ text: @autoclosure () -> String) {
        let text = text()
        log.debug("\(text, privacy: .public)")
    }

    func notice(_ text: @autoclosure () -> String) {
        let text = text()
        log.notice("\(text, privacy: .public)")
    }

    func error(_ text: @autoclosure () -> String) {
        let text = text()
        log.error("\(text, privacy: .public)")
    }
}
