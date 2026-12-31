import Foundation
import Testing
@testable import VoiceScript

@Suite struct OpusPackTests {
    @Test func `речь для телевизора весит вдвое меньше прежнего`() throws {
        let rate = 44100, seconds = 4
        let sound = (0..<rate * seconds).map { Int16(12000 * sin(Double($0) * 0.03) * sin(Double($0) / 9000)) }
        let packed = try #require(OpusPack.pack(sound, rate: rate)), old = try #require(Adts.pack(sound, rate: rate))
        #expect(packed.count < 12_000 && !old.isEmpty)
        var place = 4, count = 0
        while place + 2 <= packed.count {
            place += 2 + Int(packed[place]) << 8 + Int(packed[place + 1])
            count += 1
        }
        #expect(place == packed.count, "куски кончаются ровно с посылкой")
        #expect(abs(count * 60 - seconds * 1000) <= 180, "по 60 мс: \(count)")
        #expect(OpusPack.pack([], rate: rate) == nil)
        // Пример для проверки на настоящем телевизоре: сырой звук на входе, посылка на выходе.
        if let from = ProcessInfo.processInfo.environment["AXR_RAW"], let copy = ProcessInfo.processInfo.environment["AXR_OPUS"] {
            let raw = try Data(contentsOf: URL(filePath: from)).withUnsafeBytes { Array($0.bindMemory(to: Int16.self).prefix(rate * 12)) }
            try #require(OpusPack.pack(raw, rate: rate)).write(to: URL(filePath: copy))
            try #require(Adts.pack(raw, rate: rate)).write(to: URL(filePath: copy + ".aac"))
        }
    }
}
