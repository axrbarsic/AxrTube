import Foundation
import Testing
@testable import AxrTube

@Suite("Комната через камеру")
struct RoomTests {
    /// Слева близко, справа далеко.
    private let slope = (0..<10000).map { 1 + Float($0 % 100) / 25 }

    @Test("Ближнее ближе к единице, дальнее к нулю")
    func order() {
        var range: (low: Float, high: Float)?
        let near = RoomDepth.near(slope, range: &range, before: [])
        #expect(near[0] > 0.95 && near[99] < 0.05 && near[20] > near[60])
    }

    @Test("Ровная стена не превращается в горы")
    func wall() {
        var range: (low: Float, high: Float)?
        let near = RoomDepth.near((0..<10000).map { 2 + Float($0 % 7) * 0.002 }, range: &range, before: [])
        #expect((near.max() ?? 1) - (near.min() ?? 0) < 0.05)
    }

    @Test("Мелкая дрожь гасится, настоящее движение проходит сразу")
    func calm() {
        var range: (low: Float, high: Float)?
        let first = RoomDepth.near(slope, range: &range, before: [])
        let trembled = RoomDepth.near(slope.map { $0 * 1.01 }, range: &range, before: first)
        #expect(zip(first, trembled).allSatisfy { abs($0 - $1) < 0.006 })
        let moved = RoomDepth.near(slope.reversed(), range: &range, before: trembled)
        #expect(moved[99] > 0.95 && moved[0] < 0.05)
    }

    @Test("Испорченный ответ оставляет прежнюю глубину")
    func broken() {
        var range: (low: Float, high: Float)?
        let first = RoomDepth.near(slope, range: &range, before: [])
        #expect(RoomDepth.near([Float](repeating: .nan, count: 10000), range: &range, before: first) == first)
    }

    @Test("Пальцем комнату не вывернуть, отпустил — вернулась")
    func turn() {
        var room = RoomState()
        room.drag(SIMD2(3, -3))
        for _ in 0..<240 { room.advance(by: 1 / 120, level: 0, hit: 0, hasDepth: true, calm: true) }
        #expect(abs(room.turn.x - 0.34) < 0.01 && abs(room.turn.y - 0.34) < 0.01)
        room.drag(nil)
        for _ in 0..<240 { room.advance(by: 1 / 120, level: 0, hit: 0, hasDepth: true, calm: true) }
        #expect(abs(room.turn.x) < 0.01 && room.ready > 0.9)
    }

    @Test("Удар пускает одну волну, и она уходит")
    func wave() {
        var room = RoomState()
        for _ in 0..<12 { room.advance(by: 1 / 120, level: 1, hit: 0.8, hasDepth: true, calm: false) }
        #expect(room.sweep > 0.05)
        for _ in 0..<240 { room.advance(by: 1 / 120, level: 1, hit: 0.8, hasDepth: true, calm: false) }
        #expect(room.sweep == 0)
    }

    @Test("Знаков хватает на весь лист")
    func signs() { #expect(RoomGlyphs.signs.count >= RoomGlyphs.perSide * RoomGlyphs.perSide) }
}
