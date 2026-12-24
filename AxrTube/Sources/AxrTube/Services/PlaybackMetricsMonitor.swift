#if os(iOS) && canImport(MetricKit)
import AxrTubeCore
import MetricKit

/// Отчёты iOS о сбоях, зависаниях и расходе. Приходят сами, обычно на следующем запуске или раз в сутки,
/// и ложатся рядом с журналом вместе с местом в коде, где всё случилось.
public enum PlaybackMetricsMonitor {
    @MainActor private static let subscriber = MetricSubscriber()

    @MainActor public static func start() { MXMetricManager.shared.add(subscriber) }
}

private final class MetricSubscriber: NSObject, MXMetricManagerSubscriber, Sendable {
    private let log = AppLog(category: "System")

    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            Journal.shared.attach(payload.jsonRepresentation(), name: Self.name("metrics", payload.timeStampEnd))
        }
        log.notice("[metrickit] сводок расхода: \(payloads.count)")
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            Journal.shared.attach(payload.jsonRepresentation(), name: Self.name("diagnostics", payload.timeStampEnd))
            for crash in payload.crashDiagnostics ?? [] {
                log.error("""
                [metrickit] сбой версии \(crash.applicationVersion): исключение \(crash.exceptionType?.intValue ?? 0), \
                сигнал \(crash.signal?.intValue ?? 0), \(crash.terminationReason ?? "причина не указана")
                """)
            }
            for hang in payload.hangDiagnostics ?? [] { log.error("[metrickit] экран завис на \(hang.hangDuration.description)") }
            let heavy = (payload.cpuExceptionDiagnostics?.count ?? 0, payload.diskWriteExceptionDiagnostics?.count ?? 0)
            if heavy != (0, 0) { log.error("[metrickit] превышения: процессор \(heavy.0), запись на диск \(heavy.1)") }
        }
    }

    private static func name(_ kind: String, _ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) + "-\(kind)-\(Int(date.timeIntervalSince1970)).json"
    }
}
#endif
