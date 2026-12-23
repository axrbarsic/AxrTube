import Foundation
import Metal
import Testing
@testable import AxrModels
@testable import AxrTube

@Suite("Облако символов") @MainActor struct CloudScopeTests {
    /// Звук заданной громкости; `sharp` — резкий, меняет знак на каждом отсчёте.
    private func fly(_ seconds: Double, level: Float, sharp: Bool = false, from start: CloudState = CloudState()) -> CloudState {
        var fog = FogState(), cloud = start
        let wave = (0..<FogState.waveCount).map { sharp ? ($0 % 2 == 0 ? 0.5 : -0.5) : Float(sin(Double($0) * 0.1)) * 0.5 }
        for _ in 0..<Int(seconds * 120) {
            fog.advance(by: 1 / 120, bars: [level], wave: wave, isPlaying: true, calm: false)
            cloud.advance(fog)
        }
        return cloud
    }

    @Test func soundLeadsTheFlight() {
        let loud = fly(3, level: 0.9), quiet = fly(3, level: 0.2), silent = fly(3, level: 0)
        #expect(loud.travel > quiet.travel * 2 && quiet.travel > silent.travel)
        #expect(loud.energy > 0.7 && silent.energy == 0)
        let hushed = fly(4, level: 0, from: loud)
        #expect(hushed.energy < 0.05 && hushed.speed < loud.speed / 3)
    }

    /// Слово остаётся в облаке сгустком и летит на зрителя, пауза после него — просветом.
    @Test func wordsStayInTheCloud() {
        let word = fly(1, level: 0.9), slot = { (at: Double) in Int((at + CloudState.birth) * Double(CloudState.slotCount)) % CloudState.slotCount }
        let place = slot(word.travel - 0.05), later = fly(1.5, level: 0, from: word)
        #expect(word.heard[place] > 0.7 && later.heard[place] == word.heard[place])
        #expect(later.heard[slot(later.travel)] < 0.2)
    }

    @Test func sharpSoundsScatterAndHitsFlash() {
        #expect(fly(1, level: 0.8, sharp: true).hiss > 0.9 && fly(1, level: 0.8).hiss < 0.05)
        let struck = fly(0.1, level: 1)
        #expect(!struck.blasts.isEmpty && struck.blasts.count <= CloudState.blastCount)
        #expect(fly(2, level: 0, from: struck).blasts.isEmpty)
    }

    /// Код для видеочипа собирается уже на телефоне, поэтому ошибку в нём обязан поймать тест.
    @Test func louderSoundLightsTheCloud() async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var light: [Int] = []
        for level: Float in [0, 0.9] {
            let renderer = try await CloudRenderer(device: device)
            let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: 240, height: 120, mipmapped: false)
            info.usage = .renderTarget
            info.storageMode = .shared
            let texture = try #require(device.makeTexture(descriptor: info))
            var state = FogState(), sent: (any MTLCommandBuffer)?
            for _ in 0..<90 {
                state.advance(by: 1 / 60, bars: [level], wave: [0, 0], isPlaying: true, calm: false)
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].storeAction = .store
                renderer.draw(state, palette: .matrix, sparks: true, size: SIMD2(240, 120), into: pass) { sent = $0 }
            }
            await sent?.completed()
            var pixels = [UInt8](repeating: 0, count: 240 * 120 * 4)
            texture.getBytes(&pixels, bytesPerRow: 960, from: MTLRegionMake2D(0, 0, 240, 120), mipmapLevel: 0)
            // Считается только зелёный: непрозрачность одинакова всегда.
            light.append(stride(from: 1, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) })
        }
        #expect(light[1] > light[0] * 3 / 2, "\(light)")
    }

    @Test func buttonGoesThroughEveryStyle() {
        var style = AppSettings.ScopeStyle.fog, seen: [AppSettings.ScopeStyle] = []
        for _ in AppSettings.ScopeStyle.allCases { seen.append(style); style = style.next }
        #expect(seen == [.fog, .cloud, .beam] && style == .fog)
    }
}
