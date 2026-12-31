import Foundation

/// Свёрнутое приложение iPhone закрывает, если за минуту оно заняло процессор больше чем на 48 секунд.
/// Держимся ниже с запасом, а в этих пределах работаем без лишних передышек. Считает всё приложение, не только голос.
public struct Budget: Sendable {
    static let window = 60.0, most = 40.0
    private var marks: [(at: Double, own: Double)] = []
    private var last = 0.0

    public init() {}

    /// Приложение на экране: предела нет, счёт начнётся заново.
    public mutating func reset() { marks = [] }

    /// Сколько процессора ушло на последнюю фразу: следующая возьмёт примерно столько же.
    public mutating func spent(_ own: Double) { last = own }

    /// Можно ли браться за следующую фразу.
    public mutating func hasRoom(at now: Double = ProcessInfo.processInfo.systemUptime, own: Double = Effort.processor) -> Bool {
        if marks.last.map({ now - $0.at >= 0.5 }) ?? true { marks.append((now, own)) }
        while marks.count > 1, marks[1].at <= now - Self.window { marks.removeFirst() }
        return own - marks[0].own + last <= Self.most
    }
}
