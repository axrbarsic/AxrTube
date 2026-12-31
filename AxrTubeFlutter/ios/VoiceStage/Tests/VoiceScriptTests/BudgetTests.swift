import Testing
@testable import VoiceScript

@Suite struct BudgetTests {
    /// Фраза занимает два ядра на две секунды. Ни в какую минуту подряд предел системы не превышен, а простоя сверх нужного нет.
    @Test func `в фоне процессор занят не больше отведённого`() {
        var budget = Budget(), now = 0.0, own = 0.0, trail: [(at: Double, own: Double)] = []
        while now < 600 {
            trail.append((now, own))
            if budget.hasRoom(at: now, own: own) {
                now += 2
                own += 4
                budget.spent(4)
            } else { now += 0.1 }
        }
        for end in trail {
            guard let start = trail.last(where: { $0.at <= end.at - 60 }) else { continue }
            #expect(end.own - start.own <= 46)
        }
        #expect(own > 600 * 0.55, "и работы сделано много: \(own)")
    }
}
