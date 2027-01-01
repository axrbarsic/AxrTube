import Testing
@testable import VoiceScript

@Suite struct TallyTests {
    @Test func `раз в минуту в фоне рассказывает, куда ушёл процессор`() {
        var tally = Tally()
        #expect(tally.look(isAway: false, at: 0, own: 0) == nil)
        #expect(tally.look(isAway: true, at: 10, own: 5) == nil)
        tally.add(own: 30, speech: 21)
        #expect(tally.look(isAway: true, at: 69, own: 40) == nil)
        #expect(tally.look(isAway: true, at: 71, own: 44) == "в фоне за 61 с: процессор 39 с, из них голос 30 с; фраз 1, речи 21 с")
        #expect(tally.look(isAway: true, at: 131, own: 50) == "в фоне за 60 с: процессор 6 с, из них голос 0 с; фраз 0, речи 0 с")
    }

    /// Для телевизора сначала важен запас, а уже потом красота.
    @Test func `подробный голос только тогда, когда запас набран`() {
        let script = Script((0..<100).map { Phrase(at: Double($0) * 5, end: Double($0 + 1) * 5, text: "Двадцать букв фразы.") }, ahead: 900, calm: 300)
        var steps: [Int] = []
        while let task = script.task(at: 0) {
            steps.append(task.steps)
            script.keep(task, Array(repeating: 1, count: 200), rate: 100, spent: 0.4)
        }
        #expect(steps.count == 100)
        #expect(steps[...60].allSatisfy { $0 == Script.few } && steps[61...].allSatisfy { $0 == Script.many })
    }
}
