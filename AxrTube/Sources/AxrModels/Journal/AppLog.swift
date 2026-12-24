import os

/// Журнал частей приложения: пишет и в журнал системы, и в файл на iPhone.
public struct AppLog: Sendable {
    private let log: Logger
    private let area: String

    public init(category: String) {
        (log, area) = (Logger(subsystem: appSubsystem, category: category), category)
    }

    /// Мелочи для отладки: в файл не попадают.
    public func debug(_ text: @autoclosure () -> String) {
        let text = text()
        log.debug("\(text, privacy: .public)")
    }

    public func notice(_ text: @autoclosure () -> String) {
        let text = text()
        log.notice("\(text, privacy: .public)")
        Journal.shared.add(.notice, area, text)
    }

    public func error(_ text: @autoclosure () -> String) {
        let text = text()
        log.error("\(text, privacy: .public)")
        Journal.shared.add(.error, area, text)
    }
}
