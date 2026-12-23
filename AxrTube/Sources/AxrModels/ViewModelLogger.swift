import os

/// Журнал системы для логики экранов.
package struct ViewModelLogger: Sendable {
    private let log: Logger

    package init(subsystem: String = appSubsystem, category: String) {
        log = Logger(subsystem: subsystem, category: category)
    }

    package func debug(_ text: String) { write(text, .debug) }
    package func notice(_ text: String) { write(text, .default) }
    package func error(_ text: String) { write(text, .error) }

    private func write(_ text: String, _ level: OSLogType) { log.log(level: level, "\(text, privacy: .public)") }
}
