import CoreGraphics
import Foundation
import Testing
@testable import AxrModels
@testable import AxrTube

@Suite("Ковёр из стенограммы") @MainActor struct CarpetTests {
    /// Первая фраза лежит ближе всех, следующие уходят к горизонту, и палец находит каждую.
    @Test func linesGoTowardsTheHorizon() throws {
        let page = try #require(SheetPage(SheetTests.script, around: 10, width: 410, scale: 1, style: .carpetStrip))
        let now = try #require(page.place(line: 10, word: 0)), next = try #require(page.place(line: 11, word: 0))
        let sameRow = try #require(page.place(line: 10, word: 1))
        #expect(next.maxY <= now.minY && sameRow.minY == now.minY && sameRow.minX > now.maxX)
        #expect(page.words.joined().allSatisfy { $0.minY >= -0.01 && $0.maxY <= page.size.height + 0.01 })
        for line in page.lines {
            for word in 0..<4 { #expect(page.line(at: try #require(page.place(line: line, word: word)).midY) == line) }
        }
    }

    /// Буквы нарисованы именно там, где их ищет плашка.
    @Test func lettersLieInsideTheirPlaces() throws {
        let page = try #require(SheetPage(SheetTests.script, around: 10, width: 410, scale: 1, style: .carpetStrip))
        func ink(_ rect: CGRect) -> Int {
            (Int(rect.minY)..<Int(rect.maxY)).reduce(0) { sum, y in
                sum + (Int(rect.minX)..<Int(rect.maxX)).reduce(0) { $0 + Int(page.pixels[y * page.pixelWidth + $1]) }
            }
        }
        let all = page.pixels.reduce(0) { $0 + Int($1) }
        #expect(page.words.joined().reduce(0) { $0 + ink($1) } > all * 9 / 10)
    }

    @Test func hugePageFitsTheChip() throws {
        let page = try #require(SheetPage(SheetTests.script, around: 10, width: 120, scale: 3, style: .carpetStage))
        #expect(page.pixelHeight <= 16_384)
    }

    /// Там, где на экране держится звучащая строка, палец попадает ровно в неё.
    @Test func fingerFindsTheReadingLine() {
        let window = SIMD2<Float>(410, 240), view = CarpetView(window: window)
        let spot = view.ground(CGPoint(x: 100, y: Double(view.reading)))
        #expect(abs(spot.x - 100) < 0.1 && abs(spot.y - CGFloat(view.rest)) < 0.1)
        #expect(abs(SheetStyle.carpetStrip.rest(in: CGSize(width: 410, height: 240)) - CGFloat(view.rest)) < 0.1)
        #expect(view.ground(CGPoint(x: 100, y: Double(view.horizon + 40))).y < spot.y)
        #expect(view.ground(CGPoint(x: 100, y: 239)).y > spot.y)
        // Размер ковра не зависит от манёвра: иначе звучащая строка прыгала бы.
        var path = FlightPath()
        path.advance(by: 3, energy: 1)
        #expect(CarpetView(window: window, path: path).plane == view.plane && CarpetView(window: window, path: path).roll != 0)
    }

    /// Камера кренится в обе стороны, снижается и поднимается, но не переворачивается и не ныряет под волны.
    @Test func flightBanksBothWaysAndStaysAloft() {
        var path = FlightPath(), rolls: [Float] = [], heights: [Float] = [], jumps: Float = 0
        for _ in 0..<(120 * 60) {
            let before = path
            path.advance(by: 1.0 / 120, energy: 0.6)
            rolls.append(path.roll)
            heights.append(path.height)
            jumps = max(jumps, abs(path.roll - before.roll), abs(path.side - before.side), abs(path.height - before.height))
        }
        #expect(rolls.min()! < -0.15 && rolls.max()! > 0.15 && rolls.allSatisfy { abs($0) < 0.3 })
        #expect(heights.min()! < 0.85 && heights.max()! > 1.15 && heights.allSatisfy { $0 > 0.65 })
        #expect(jumps < 0.02)
    }

    /// Ковёр собирается видеочипом, дышит голосом, успокаивается в тишине и закрывает низ окна даже на громком месте.
    @Test(arguments: [false, true]) func breathesAndCoversTheFloor(isStage: Bool) async throws {
        let size = isStage ? SIMD2<Float>(440, 900) : SIMD2<Float>(410, 240)
        guard let stage = try await SheetTests.Stage(style: isStage ? .carpetStage : .carpetStrip, size: size) else { return }
        await stage.play(90) { $0 / 12 % 2 == 0 ? 1 : 0.1 }
        #expect(stage.bend > 2 && stage.bend < 160)
        let picture = stage.picture, width = Int(size.x), row = Int(size.y) - 2
        let floor = (0..<width).map { Int(picture[(row * width + $0) * 4 + 1]) }
        #expect(floor.min()! > 15, "дыра под ковром: \(floor.min()!)")
        await stage.play(500) { _ in 0 }
        #expect(stage.bend < 0.5)
    }

    @Test func buttonSwitchesOnlyLiveStyles() {
        #expect(AppSettings.TranscriptStyle.sheet.other == .carpet && AppSettings.TranscriptStyle.carpet.other == .sheet)
        #expect(AppSettings.TranscriptStyle.calm.other == .sheet)
    }
}
