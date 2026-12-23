import CoreGraphics
import Foundation
import ImageIO
import Metal
import Testing
@testable import AxrModels
@testable import AxrYouTube
@testable import AxrTubeCore
@testable import AxrTube

@Suite("Резиновое полотно стенограммы") @MainActor struct SheetTests {
    static let size = SIMD2<Float>(378, 230)
    static let script = SpokenTranscript(cues: (0..<40).map {
        CaptionCue(startTime: Double($0) * 4, endTime: Double($0) * 4 + 4,
                   text: "Вы можете поддержать это видео лайком и подпиской на канал \($0).")
    })

    /// Полотно с голосом заданной громкости. Возвращает само полотно и последний кадр.
    @MainActor final class Stage {
        let renderer: SheetRenderer, page: SheetPage, texture: any MTLTexture
        var sheet = SheetState(), fog = FogState()

        private let size: SIMD2<Float>, rest: CGFloat

        init?(scale: Int = 1, style: SheetStyle = .strip, size: SIMD2<Float> = SheetTests.size) async throws {
            (self.size, rest) = (size, style.rest(in: CGSize(width: Double(size.x), height: Double(size.y))))
            let width = Int(size.x), height = Int(size.y)
            guard let device = MTLCreateSystemDefaultDevice() else { return nil }
            renderer = try await SheetRenderer(device: device, style: style)
            page = try #require(SheetPage(SheetTests.script, around: 10, width: CGFloat(width), scale: CGFloat(scale), style: style))
            renderer.show(page)
            let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: width * scale, height: height * scale, mipmapped: false)
            info.usage = .renderTarget
            info.storageMode = .shared
            texture = try #require(device.makeTexture(descriptor: info))
            let first = try #require(page.place(line: 10, word: 0))
            sheet.jump(to: first, rest: rest)
        }

        private func bands(_ loud: Float) -> [Float] { (0..<WavesState.bandCount).map { 0.2 + loud * (abs($0 % 9 - 4) < 2 ? 0.6 : 0.1) } }

        func play(_ frames: Int, palette: FogPalette = .matrix, isPlaying: Bool = true, rate: Double = 60, loud: (Int) -> Float) async {
            for frame in 0..<frames {
                fog.advance(by: 1 / rate, bars: Array(repeating: loud(frame), count: 56), wave: [0, 0], bands: bands(loud(frame)), isPlaying: isPlaying, calm: false)
                sheet.advance(by: 1 / rate, swing: fog.swing, rest: rest)
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].clearColor = palette.backdrop
                pass.colorAttachments[0].storeAction = .store
                await withCheckedContinuation { done in
                    renderer.draw(sheet, voice: fog, palette: palette, size: size, into: pass) { buffer in
                        buffer.addCompletedHandler { _ in done.resume() }
                    }
                }
                sheet.spendKnock()
            }
        }

        var bend: Float { renderer.shifts.map { ($0 * $0).sum().squareRoot() }.max() ?? 0 }

        var picture: [UInt8] {
            var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
            texture.getBytes(&bytes, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
            return bytes
        }
    }

    @Test func pageKeepsEveryWordInsideAndFindsLines() throws {
        let page = try #require(SheetPage(Self.script, around: 10, width: 378, scale: 1))
        #expect(page.lines == 5..<19 && page.covers(10, of: 40) && !page.covers(17, of: 40))
        #expect(page.words.joined().allSatisfy { $0.minX >= 17 && $0.maxX <= 361 })
        let word = try #require(page.place(line: 12, word: 3))
        #expect(page.line(at: word.midY) == 12 && page.place(line: 30, word: 0) == nil)
        #expect(page.pixels.contains { $0 > 200 })
        #expect(SheetPage(Self.script, around: 0, width: 378, scale: 1)?.covers(0, of: 40) == true)
    }

    /// Дышит только голосом: в тишине полотно ложится и лежит ровно.
    @Test func breathesWithVoiceAndRestsInSilence() async throws {
        guard let stage = try await Stage() else { return }
        await stage.play(360) { _ in 0 }
        #expect(stage.bend < 0.5)
        await stage.play(60) { $0 / 12 % 2 == 0 ? 0.9 : 0.1 }
        let loud = stage.bend
        #expect(loud > 4 && loud < 80)
        await stage.play(360) { _ in 0 }
        #expect(stage.bend < 0.5)
    }

    /// На весь экран то же полотно крупнее: текста хватает до самого низа, и оно так же дышит и успокаивается.
    @Test func fillsTheWholeScreen() async throws {
        guard let stage = try await Stage(style: .stage, size: SIMD2(440, 956)) else { return }
        let last = try #require(stage.page.words.last?.last), first = try #require(stage.page.place(line: 10, word: 0))
        #expect(last.maxY - first.midY > 956 * 0.46)
        await stage.play(60) { $0 / 12 % 2 == 0 ? 0.9 : 0.1 }
        #expect(stage.bend > 4 && stage.bend < 120)
        await stage.play(400) { _ in 0 }
        #expect(stage.bend < 0.5)
    }

    @Test func followsFingerAndSpringsBack() async throws {
        guard let stage = try await Stage() else { return }
        await stage.play(300) { _ in 0 }
        stage.sheet.touch(CGPoint(x: 190, y: 120))
        stage.sheet.move(to: CGPoint(x: 260, y: 160))
        await stage.play(30) { _ in 0 }
        #expect(stage.bend > 60 && !stage.sheet.isSettled)
        stage.sheet.release()
        await stage.play(12) { _ in 0 }
        let swinging = stage.bend
        await stage.play(400) { _ in 0 }
        #expect(swinging > 5 && stage.bend < 0.5 && stage.sheet.isSettled)
    }

    /// На 120 кадрах полотно движется так же, как на 60, только плавнее.
    @Test func movesTheSameAtAnyRate() async throws {
        var bends: [Float] = []
        for rate in [60, 120] {
            guard let stage = try await Stage() else { return }
            await stage.play(rate * 2, rate: Double(rate)) { Float(0.5 + 0.4 * sin(Double($0) / Double(rate) * 14)) }
            stage.sheet.touch(CGPoint(x: 190, y: 120))
            stage.sheet.move(to: CGPoint(x: 250, y: 150))
            await stage.play(rate / 2, rate: Double(rate)) { _ in 0.5 }
            bends.append(stage.bend)
        }
        #expect(abs(bends[0] - bends[1]) < bends[0] * 0.08, "\(bends)")
    }

    @Test func meterCountsFramesAndForgivesOneHiccup() {
        var meter = FrameMeter(), now = 0.0, rates: [Int] = []
        func run(_ seconds: Double, _ rate: Double) {
            for _ in 0..<Int(seconds * rate) { now += 1 / rate; if let found = meter.tick(at: now) { rates.append(found) } }
        }
        run(3.1, 120)
        #expect(rates == [120] && !meter.isSlow)
        run(3, 60)
        #expect(!meter.isSlow)
        run(6.2, 60)
        #expect(meter.isSlow)
        meter.pause()
        #expect(!meter.isSlow)
        // Экран сам перешёл на 80 кадров: эффект успевает, чёткость снижать не за что.
        for _ in 0..<800 { now += 1.0 / 80; _ = meter.tick(at: now, granted: 80) }
        #expect(!meter.isSlow)
    }

    @Test func pageChangeDoesNotMoveText() throws {
        let first = try #require(SheetPage(Self.script, around: 10, width: 378, scale: 1))
        let second = try #require(SheetPage(Self.script, around: 16, width: 378, scale: 1))
        let old = try #require(first.place(line: 15, word: 2)), new = try #require(second.place(line: 15, word: 2))
        var sheet = SheetState()
        sheet.jump(to: old, rest: 124)
        let before = Float(old.minY) - sheet.scroll
        sheet.shift(by: new.minY - old.minY)
        #expect(abs(Float(new.minY) - sheet.scroll - before) < 0.01 && abs(sheet.plate.minY - new.minY) < 0.01)
    }
}
