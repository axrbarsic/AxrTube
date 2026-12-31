import Testing
@testable import VoiceScript

@Suite struct ScriptTests {
    private func script(count: Int = 40, step: Double = 4) -> Script {
        Script((0..<count).map { Phrase(at: Double($0) * step, end: Double($0 + 1) * step, text: "Двадцать букв фразы.") })
    }

    private func fill(_ script: Script, _ position: Double, length: Int = 1300, spent: Double = 0.5) -> Int {
        var count = 0
        while let task = script.task(at: position) {
            script.keep(task, Array(repeating: 1, count: length), rate: 1000, spent: spent)
            count += 1
        }
        return count
    }

    @Test func `готовит на полторы минуты вперёд, каждая фраза звучит один раз`() {
        let script = script()
        #expect(fill(script, 0) == 23)
        #expect(script.supply(at: 0) >= Script.ahead)
        #expect(script.due(at: 0.01)?.at == 0)
        #expect(script.due(at: 0.04) == nil)
        #expect(script.isNear(3.8))
        #expect(script.due(at: 4.01)?.at == 4)
    }

    @Test func `длинные фразы ускоряются и не ложатся друг на друга`() throws {
        let script = script(step: 1), task = try #require(script.task(at: 0))
        #expect(task.speed > 1.3 && task.speed <= 1.4 && task.steps == Script.few)
        for _ in 0..<2 { script.keep(try #require(script.task(at: 0)), Array(repeating: 1, count: 1500), rate: 1000, spent: 0.3) }
        #expect(script.due(at: 0)?.at == 0)
        #expect(try abs(#require(script.due(at: 1.6)).at - 1.58) < 0.001)
    }

    @Test func `после перемотки старое не договаривает`() {
        let script = script()
        _ = fill(script, 0)
        script.jump(to: 41)
        #expect(script.due(at: 41) == nil)
        #expect(script.due(at: 44.01)?.at == 44)
        script.jump(to: 0)
        #expect(script.due(at: 0)?.at == 0)
    }

    @Test func `медленный телефон пропускает безнадёжное, свёрнутый бережёт процессор`() throws {
        let slow = script()
        slow.keep(try #require(slow.task(at: 0)), Array(repeating: 1, count: 1000), rate: 1000, spent: 4)
        #expect(slow.ratio < 1)
        #expect(try #require(slow.task(at: 3.9)).index >= 2)
        let fast = script()
        _ = fill(fast, 0)
        #expect(fast.task(at: 60)?.steps == Script.many)
        #expect(fast.task(at: 60, isSparing: true)?.steps == Script.few)
    }

    @Test func `тишина по краям срезана, громкость ровная`() {
        let sound = (0..<1000).map { (400...600).contains($0) ? Float(0.3) : 0 }
        let trimmed = sound.withUnsafeBufferPointer { Script.trim($0, rate: 1000) }
        #expect(trimmed.count == 270)
        #expect(abs(Double(trimmed.max() ?? 0) - 0.9 * 32767) < 2)
    }

    @Test func `ждёт перевода фразы, пустую пропускает`() throws {
        let script = Script((0..<3).map { Phrase(at: Double($0) * 4, end: Double($0 + 1) * 4, text: nil) })
        #expect(script.task(at: 0) == nil)
        script.tell(0, "")
        script.tell(1, "Двадцать букв фразы.")
        script.tell(9, "мимо")
        let task = try #require(script.task(at: 0))
        #expect(task.index == 1)
        script.keep(task, Array(repeating: 1, count: 1300), rate: 1000, spent: 0.5)
        #expect(script.task(at: 0) == nil)
        #expect(script.due(at: 0.01) == nil)
        #expect(script.due(at: 4.01)?.at == 4)
    }
}
