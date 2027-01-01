import Foundation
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

    @Test func `пустые фразы запас не обрывают`() {
        let script = Script([Phrase(at: 0, end: 4, text: ""), Phrase(at: 4, end: 8, text: "Слова."), Phrase(at: 8, end: 12, text: nil)])
        _ = fill(script, 0)
        #expect(script.supply(at: 0) == 8)
    }

    @Test func `длинные фразы ускоряются и не ложатся друг на друга`() throws {
        let script = script(step: 1), task = try #require(script.task(at: 0))
        #expect(task.speed > 1.3 && task.speed <= Script.fastest && task.steps == Script.few)
        for _ in 0..<2 { script.keep(try #require(script.task(at: 0)), Array(repeating: 1, count: 1500), rate: 1000, spent: 0.3) }
        #expect(script.due(at: 0)?.at == 0)
        #expect(try abs(#require(script.due(at: 1.6)).at - 1.58) < 0.001)
    }

    @Test func `опоздали с началом: всё следующее сдвигается, расписание об этом знает`() throws {
        let script = script(count: 3, step: 2)
        for _ in 0..<3 { script.keep(try #require(script.task(at: 0)), Array(repeating: 1, count: 1900), rate: 1000, spent: 0.3) }
        let turn = script.plan.turn
        #expect(script.due(at: 1.5)?.at == 1.5)
        let plan = script.plan
        #expect(plan.turn > turn)
        #expect(plan.slots.map(\.index) == [0, 1, 2])
        #expect(abs(plan.slots[1].at - 3.48) < 0.001 && abs(plan.slots[2].at - 5.46) < 0.001)
        // Перемотали: прежнее опоздание забыто.
        script.jump(to: 2)
        #expect(script.plan.slots.map(\.at) == [2, 4])
    }

    @Test func `отстал безнадёжно: фраза пропускается, голос догоняет`() throws {
        let script = script(count: 12, step: 1)
        var asked: [Int] = []
        while let task = script.task(at: 0) {
            asked.append(task.index)
            script.keep(task, Array(repeating: 1, count: 3000), rate: 1000, spent: 0.3)
        }
        #expect(asked.count < 12)
        #expect(script.plan.slots.allSatisfy { $0.at - Double($0.index) <= Script.behind })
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
        #expect((0.13...0.2).contains(Double(trimmed.max() ?? 0) / 32767))
    }

    @Test func `резкий звук не делает фразу тихой`() {
        let rate = 44_100
        func phrase(_ loud: Float, click: Float) -> [Float] {
            (0..<rate).map { $0 == 9000 ? click : loud * sin(Float($0) * 0.03) }
        }
        let smooth = Loudness.level(phrase(0.3, click: 0.3), rate: rate), sharp = Loudness.level(phrase(0.1, click: 0.6), rate: rate)
        for one in [smooth, sharp] {
            #expect(abs(Loudness.of(one, rate: rate) - Loudness.goal) < 0.006)
            #expect((one.map(abs).max() ?? 1) <= Loudness.top + 0.001)
        }
        #expect(Loudness.level([], rate: rate).isEmpty && Loudness.level([0, 0], rate: rate) == [0, 0])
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
        // Дальше в ролике услышали ещё одну фразу.
        script.more([Phrase(at: 12, end: 16, text: nil)])
        script.tell(2, "")
        script.tell(3, "Двадцать букв фразы.")
        #expect(script.task(at: 5)?.index == 3)
    }

    @Test func `пока неизвестно, кто говорит, далёкие фразы ждут, а близкие звучат общим голосом`() {
        let script = script()
        script.cast([:], isWhole: false, at: 0)
        #expect(fill(script, 0) == 3)
        script.cast([3: 7, 4: 2], isWhole: false, at: 0)
        #expect(script.task(at: 0)?.voice == 7)
        #expect(fill(script, 0) == 2)
        script.cast([:], isWhole: true, at: 0)
        #expect(script.task(at: 0)?.voice == nil)
        #expect(fill(script, 0) == 18)
    }

    @Test func `готовое чужим голосом переделывается, если ещё есть время`() {
        let script = script()
        _ = fill(script, 0)
        script.cast([1: 7, 5: 7, 6: 7, 99: 1], isWhole: true, at: 0)
        #expect(fill(script, 0) == 2)
        script.cast([5: 7], isWhole: true, at: 0)
        #expect(fill(script, 0) == 0)
    }
}
