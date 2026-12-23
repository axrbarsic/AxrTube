import Foundation
import os

/// Реальный сетевой расход. Пока ответ идёт, байты спрашиваются у самой загрузки, а в конце сверяются
/// с метриками URLSession: там виден сжатый размер вместе с заголовками.
public final class TrafficMeter: Sendable {
    public static let shared = TrafficMeter()
    /// Сколько секунд помнит счётчик.
    public static let window = 60
    /// На столько частей делится секунда: скорость меняется сразу, а не раз в секунду.
    static let partsPerSecond = 10

    public struct Snapshot: Equatable, Sendable {
        /// Байты по десятым долям секунды `timeIntervalSinceReferenceDate`.
        var parts: [Int: Double] = [:]
        public fileprivate(set) var video = 0
        public fileprivate(set) var launch = 0

        /// Байты за последнюю секунду.
        public func speed(at now: Date) -> Double {
            let last = TrafficMeter.part(now)
            return (last - TrafficMeter.partsPerSecond + 1...last).reduce(0) { $0 + (parts[$1] ?? 0) }
        }

        /// Скорость за последние `seconds`, от старой к новой.
        public func curve(at now: Date, seconds: Double, points: Int) -> [Double] {
            (0..<points).map { speed(at: now.addingTimeInterval(-seconds * Double(points - 1 - $0) / Double(points - 1))) }
        }

        public func isQuiet(at now: Date) -> Bool {
            let oldest = TrafficMeter.part(now) - TrafficMeter.window * TrafficMeter.partsPerSecond
            return !parts.contains { $0.key >= oldest && $0.value > 0 }
        }
    }

    /// Загрузка, которая ещё идёт.
    private struct Transfer {
        /// Сколько байт пришло; `nil`, если до конца ответа этого не узнать.
        let received: @Sendable () -> Int?
        var counted = 0
        var seen: Date
    }

    private struct State {
        var total = Snapshot()
        var transfers: [ObjectIdentifier: Transfer] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    public var snapshot: Snapshot { snapshot(at: .now) }

    func snapshot(at now: Date) -> Snapshot {
        state.withLock { value in
            for (id, transfer) in value.transfers {
                guard let received = transfer.received() else { continue }
                Self.add(received - transfer.counted, from: transfer.seen, to: now, in: &value.total)
                value.transfers[id]?.counted = max(received, transfer.counted)
                value.transfers[id]?.seen = now
            }
            return value.total
        }
    }

    public func startVideo() { state.withLock { $0.total.video = 0 } }

    func began(_ id: ObjectIdentifier, at now: Date = .now, received: @escaping @Sendable () -> Int?) {
        state.withLock { $0.transfers[id] = Transfer(received: received, seen: now) }
    }

    /// `bytes` — всё, что прошло по сети за эту загрузку; уже посчитанное второй раз не прибавляется.
    func finished(_ id: ObjectIdentifier, bytes: Int, from start: Date, to end: Date) {
        state.withLock { value in
            let transfer = value.transfers.removeValue(forKey: id)
            let counted = transfer?.counted ?? 0
            let from = counted > 0 ? max(start, transfer?.seen ?? start) : start
            Self.add(bytes - counted, from: from, to: end, in: &value.total)
        }
    }

    public func record(bytes: Int, from start: Date, to end: Date) {
        state.withLock { Self.add(bytes, from: start, to: end, in: &$0.total) }
    }

    fileprivate static func part(_ date: Date) -> Int {
        Int((date.timeIntervalSinceReferenceDate * Double(partsPerSecond)).rounded(.down))
    }

    /// Раскладывает байты равномерно по времени, пока ответ шёл по сети.
    private static func add(_ bytes: Int, from start: Date, to end: Date, in value: inout Snapshot) {
        guard bytes > 0 else { return }
        value.video += bytes
        value.launch += bytes
        let scale = Double(partsPerSecond), last = end.timeIntervalSinceReferenceDate * scale
        let first = max(min(start.timeIntervalSinceReferenceDate * scale, last - 0.001), last - Double(window) * scale)
        for part in Int(first.rounded(.down))...Int(last.rounded(.down)) {
            let share = min(last, Double(part + 1)) - max(first, Double(part))
            if share > 0 { value.parts[part, default: 0] += Double(bytes) * share / (last - first) }
        }
        let oldest = Int(last) - (window + 5) * partsPerSecond
        if value.parts.count > (window + 10) * partsPerSecond { value.parts = value.parts.filter { $0.key >= oldest } }
    }
}

/// Делегат сетевых сессий приложения. Считает байты; наследники добавляют своё
/// поведение (например, запрет переадресации), не теряя счёта.
open class TrafficMeterDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public static let shared = TrafficMeterDelegate()

    public final func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        TrafficMeter.shared.began(ObjectIdentifier(task)) {
            // Сжатый ответ система отдаёт уже распакованным: его настоящий размер узнаем в конце.
            guard let response = task.response as? HTTPURLResponse,
                  response.value(forHTTPHeaderField: "Content-Encoding") == nil else { return nil }
            return Int(task.countOfBytesReceived)
        }
    }

    public final func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let network = metrics.transactionMetrics.filter { $0.resourceFetchType == .networkLoad }
        let bytes = network.reduce(0) {
            $0 + $1.countOfRequestHeaderBytesSent + $1.countOfRequestBodyBytesSent
                + $1.countOfResponseHeaderBytesReceived + $1.countOfResponseBodyBytesReceived
        }
        let end = network.last?.responseEndDate ?? metrics.taskInterval.end
        TrafficMeter.shared.finished(ObjectIdentifier(task), bytes: Int(bytes),
                                     from: network.first?.responseStartDate ?? end, to: end)
    }
}

public enum TrafficFormatter {
    /// Десятичные единицы, как в тарифах операторов.
    public static func bytes(_ value: Double) -> String {
        if value < 999_500 { return "\(Int((value / 1_000).rounded())) КБ" }
        let (scaled, unit) = value < 999_500_000 ? (value / 1e6, "МБ") : (value / 1e9, "ГБ")
        let text = String(format: scaled < 99.95 ? "%.1f" : "%.0f", scaled)
        return "\(text.replacingOccurrences(of: ".", with: ",")) \(unit)"
    }

    /// Килобайты без округления до мегабайт, пока число легко прочитать.
    public static func kilobytes(_ value: Int) -> String {
        guard value < 99_999_500 else { return bytes(Double(value)) }
        let digits = String(Int((Double(value) / 1_000).rounded()))
        return digits.count > 3 ? "\(digits.dropLast(3))\u{202F}\(digits.suffix(3)) КБ" : "\(digits) КБ"
    }

    public static func speed(_ value: Double) -> String { bytes(value) + "/с" }

    /// Верх шкалы меняется ступенями, чтобы график не дышал от каждого куска.
    public static func scaleTop(_ peak: Double) -> Double {
        var top = 50_000.0
        while top < peak { top *= 2 }
        return top
    }
}
