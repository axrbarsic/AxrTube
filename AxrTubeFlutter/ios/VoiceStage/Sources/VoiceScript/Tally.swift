import Foundation

/// Раз в минуту говорит, сколько процессора ушло у свёрнутого приложения и сколько из этого взял голос.
public struct Tally: Sendable {
    static let window = 60.0
    private var from: (at: Double, own: Double)?
    private var voice = 0.0, speech = 0.0, phrases = 0

    public init() {}

    public mutating func add(own: Double, speech: Double) {
        voice += own
        self.speech += speech
        phrases += 1
    }

    public mutating func look(
        isAway: Bool, at now: Double = ProcessInfo.processInfo.systemUptime, own: Double = Effort.processor
    ) -> String? {
        guard isAway else {
            from = nil
            return nil
        }
        guard let start = from else {
            (from, voice, speech, phrases) = ((now, own), 0, 0, 0)
            return nil
        }
        guard now - start.at >= Self.window else { return nil }
        defer { (from, voice, speech, phrases) = ((now, own), 0, 0, 0) }
        return "в фоне за \(Int(now - start.at)) с: процессор \(Int(own - start.own)) с, из них голос \(Int(voice)) с; "
            + "фраз \(phrases), речи \(Int(speech)) с"
    }
}
