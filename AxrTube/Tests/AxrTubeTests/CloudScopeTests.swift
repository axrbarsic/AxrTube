import Foundation
import Metal
import Testing
@testable import AxrModels
@testable import AxrTube

@Suite("Облако символов") @MainActor struct CloudScopeTests {
    private struct Ear {
        var fog = FogState(), cloud = CloudState()

        func after(_ seconds: Double, level: Float) -> Ear {
            var ear = self
            for _ in 0..<Int(seconds * 120) {
                ear.fog.advance(by: 1 / 120, bars: [level], wave: [0, 0], isPlaying: true, calm: false)
                ear.cloud.advance(ear.fog)
            }
            return ear
        }
    }

    @Test func soundWakesTheCloud() {
        let loud = Ear().after(4, level: 0.9), quiet = Ear().after(4, level: 0.2).cloud, silent = Ear().after(4, level: 0).cloud
        #expect(loud.cloud.drift > quiet.drift && quiet.drift > silent.drift)
        #expect(loud.cloud.energy > 0.7 && silent.energy == 0)
        #expect(loud.after(8, level: 0).cloud.energy < 0.05)
    }

    /// Голос идёт волной: сначала он в середине, потом у краёв.
    @Test func voiceSpreadsFromTheMiddle() {
        let word = Ear().after(2, level: 0.1).after(0.2, level: 0.9), later = word.after(0.6, level: 0.1).cloud.voice
        let edge = CloudState.slotCount * 3 / 4
        #expect(word.cloud.voice[0] > 0.5 && word.cloud.voice[edge] < 0.2)
        #expect(later[0] < 0.2 && later[edge] > 0.5)
    }

    /// Каждый удар зажигает молнию, и каждый раз в новом месте.
    @Test func hitsStrikeInNewPlaces() {
        let calm = Ear().after(2, level: 0.1), first = calm.after(0.15, level: 1)
        let rest = first.after(2, level: 0.1), second = rest.after(0.15, level: 1)
        #expect(first.cloud.flash > 0.3 && rest.cloud.flash < 0.05)
        #expect(first.cloud.strike == calm.cloud.strike + 1 && second.cloud.strike == rest.cloud.strike + 1)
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
