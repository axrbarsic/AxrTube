import Foundation
import Testing
@testable import VoiceScript

@Suite struct GainTests {
    private func peak(_ loud: Float, isQuiet: Bool = false) -> Float {
        var gain = Gain(isQuiet: isQuiet)
        let tone = (0..<32_000).map { Float(sin(Double($0) * 2 * .pi * 150 / 16_000)) * loud }
        return gain.apply(tone).suffix(8_000).map(abs).max() ?? 0
    }

    @Test func `далёкий голос становится громче, близкий не портится, шорох не усиливается`() {
        #expect((0.08...0.12).contains(peak(0.02)))
        #expect(peak(0.01, isQuiet: true) > 0.1)
        #expect(peak(0.95) <= 0.94)
        #expect(peak(0.0008) < 0.001)
    }

    @Test func `фраза вырезается из записи, а старая уже забыта`() throws {
        let tape = Tape(16_000)
        tape.add(Array(repeating: 0.5, count: 8_000))
        let file = try #require(tape.cut(from: 100, to: 200, rate: 16_000))
        #expect(file.prefix(4) == Data("RIFF".utf8))
        // Полсекунды: с запасом по краям, но не дальше записанного.
        #expect(file.count == 44 + 8_000 * 2)
        tape.add(Array(repeating: 0, count: 16_000))
        #expect(tape.cut(from: 0, to: 300, rate: 16_000) == nil)
        #expect(tape.cut(from: 9_000, to: 9_500, rate: 16_000) == nil)
    }
}
