import Foundation
import Metal
import simd
import Testing
@testable import AxrTube

@Suite("Рой") @MainActor struct SwarmTests {
    /// Случай с известным началом: только для проверок, в приложении его берут у системы.
    private struct Known: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    private struct Print: Hashable { let a: SIMD4<Float>, b: SIMD4<Float>, c: SIMD4<Float>, kind: Int32 }

    @Test func figuresDoNotRepeat() {
        var luck = SystemRandomNumberGenerator(), seen: Set<Print> = [], kinds: Set<Int32> = []
        for _ in 0..<100_000 {
            let figure = SwarmFigure.random(SwarmFigure.Kind.allCases, using: &luck)
            seen.insert(Print(a: figure.a, b: figure.b, c: figure.c, kind: figure.kind))
            kinds.insert(figure.kind)
            #expect((1...5).contains(figure.copies) && figure.size > 0.3 && figure.size < 1.3)
        }
        #expect(seen.count == 100_000 && kinds.count == SwarmFigure.Kind.allCases.count)
    }

    @Test func twoShowsUnderTheSameSoundDiffer() {
        var one = SwarmDirector(), two = SwarmDirector()
        for _ in 0..<1200 {
            one.advance(by: 1 / 120, energy: 0.5, flash: 0.1, hit: 0)
            two.advance(by: 1 / 120, energy: 0.5, flash: 0.1, hit: 0)
        }
        #expect(one.act != two.act && one.pose != two.pose)
    }

    @Test func neighbouringFiguresAreOfDifferentKinds() {
        var director = SwarmDirector(luck: Known(state: 5)), kinds = [director.act.main.kind], last = director.act
        for _ in 0..<(120 * 120) {
            director.advance(by: 1 / 120, energy: 0.4, flash: 0, hit: 0)
            if director.act != last { (last, kinds) = (director.act, kinds + [director.act.main.kind]) }
        }
        #expect(kinds.count > 12)
        for place in kinds.indices.dropLast(3) { #expect(Set(kinds[place..<(place + 4)]).count == 4) }
    }

    @Test func loudHitsMakeItTumbleAndCalmDoesNot() {
        var lively = SwarmDirector(luck: Known(state: 9)), calm = SwarmDirector(calm: true, luck: Known(state: 9))
        var fastest: Float = 0, calmest: Float = 0
        for frame in 0..<(120 * 20) {
            let hit: Float = frame % 90 == 0 ? 0.9 : 0
            lively.advance(by: 1 / 120, energy: 0.6, flash: hit, hit: hit)
            calm.advance(by: 1 / 120, energy: 0.6, flash: hit, hit: hit)
            (fastest, calmest) = (max(fastest, abs(lively.spin.w)), max(calmest, abs(calm.spin.w)))
            #expect(abs(lively.pose.length - 1) < 1e-6 && lively.distance > 2.5 && lively.distance < 6)
        }
        #expect(fastest > 3 && calmest == 0)
    }

    /// «Импульс» меняет форму по нескольку раз в секунду, но каждая успевает встать на место.
    @Test func pulseChangesFastButNotTooFast() {
        var director = SwarmDirector(temper: .pulse, luck: Known(state: 3)), ages: [Double] = [], last = director.act, age = 0.0
        for frame in 0..<(120 * 60) {
            director.advance(by: 1 / 120, energy: 0.6, flash: 0, hit: frame % 45 == 0 ? 0.6 : 0)
            if director.act != last { ages.append(age); last = director.act }
            age = director.age
        }
        #expect(ages.count > 120 && ages.allSatisfy { $0 >= 0.12 && $0 < 0.8 })
        #expect(director.act.spread <= 0.04)
    }

    @Test func swarmKeepsItsOwnFigures() {
        #expect(SwarmFigure.Kind.flowing.count == 15 && !SwarmFigure.Kind.flowing.contains(.tesseract))
        #expect(SwarmFigure.Kind.solid.contains(.tesseract) && !SwarmFigure.Kind.solid.contains(.heart))
    }

    /// Код для видеочипа собирается уже на телефоне, поэтому ошибку в нём обязан поймать тест.
    @Test(arguments: SwarmFigure.Kind.allCases) func everyFigureIsVisible(kind: SwarmFigure.Kind) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        // Подбирается случай, с которого рой начинает именно с этой фигуры.
        let isPulse = kind.rawValue >= SwarmFigure.Kind.tesseract.rawValue
        var temper = isPulse ? SwarmTemper.pulse : .flow
        // Одна фигура на весь снимок, иначе в кадр попала бы уже следующая.
        if isPulse { (temper.length, temper.shortest) = (60...60, 60) }
        let seed = try #require((0..<2000).first { SwarmDirector(temper: temper, luck: Known(state: $0)).act.main.kind == kind.rawValue })
        let renderer = try await SwarmRenderer(device: device, style: isPulse ? .pulse : .flow,
                                               director: SwarmDirector(temper: temper, luck: Known(state: seed)))
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: 240, height: 100, mipmapped: false)
        info.usage = .renderTarget
        info.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: info))
        var state = FogState(), sent: (any MTLCommandBuffer)?
        for _ in 0..<200 {
            state.advance(by: 1 / 60, bars: [0.5], wave: [0, 0], bands: [Float](repeating: 0.5, count: 24), isPlaying: true, calm: false)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].storeAction = .store
            renderer.draw(state, palette: .matrix, sparks: true, size: SIMD2(240, 100), into: pass) { sent = $0 }
        }
        await sent?.completed()
        #expect(sent?.error == nil)
        var pixels = [UInt8](repeating: 0, count: 240 * 100 * 4)
        texture.getBytes(&pixels, bytesPerRow: 960, from: MTLRegionMake2D(0, 0, 240, 100), mipmapLevel: 0)
        let green = stride(from: 1, to: pixels.count, by: 4).map { pixels[$0] }
        #expect(green.count { $0 > 90 } > 250, "\(kind)")
        if isPulse {
            // «Импульс» занимает весь экран, но не засвечивает его: ослепительна меньше четверти точек.
            #expect(green.count { $0 > 200 } < green.count / 4, "\(kind)")
        } else {
            // Вокруг фигуры «Роя» остаётся темнота.
            #expect(green.count { $0 < 60 } > 5000, "\(kind)")
        }
    }
}
