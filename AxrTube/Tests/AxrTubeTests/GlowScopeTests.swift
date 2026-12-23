import Foundation
import Metal
import Testing
@testable import AxrModels
@testable import AxrTube

@Suite("Живые картинки осциллографа") @MainActor struct GlowScopeTests {
    private struct Ear {
        var fog = FogState(), glow = GlowState()

        func after(_ seconds: Double, level: Float) -> Ear {
            var ear = self
            for _ in 0..<Int(seconds * 120) {
                ear.fog.advance(by: 1 / 120, bars: [level], wave: [0, 0], isPlaying: true, calm: false)
                ear.glow.advance(ear.fog)
            }
            return ear
        }
    }

    @Test func voiceTravelsAndSilenceCalms() {
        let word = Ear().after(2, level: 0.1).after(0.2, level: 0.9), later = word.after(0.7, level: 0.1).glow
        let edge = GlowState.slotCount / 2
        #expect(word.glow.voice[0] > 0.5 && word.glow.voice[edge] < 0.2)
        #expect(later.voice[0] < 0.2 && later.voice[edge] > 0.5)
        #expect(word.after(8, level: 0).glow.energy < 0.05)
    }

    /// Громкое слово остаётся высоким хребтом среди низких и уходит вдаль.
    @Test func wordBecomesARidge() throws {
        let word = Ear().after(2, level: 0.1).after(0.2, level: 0.9), later = word.after(1, level: 0.1).glow
        let peak = try #require(later.ridges.indices.max { later.ridges[$0] < later.ridges[$1] })
        #expect(peak >= 3 && later.ridges[peak] > 0.5 && later.ridges[0] < 0.2)
        #expect(later.ridges.count == GlowState.ridgeCount)
    }

    @Test func hitsFlashInNewPlaces() {
        let calm = Ear().after(2, level: 0.1), first = calm.after(0.15, level: 1)
        let rest = first.after(2, level: 0.1), second = rest.after(0.15, level: 1)
        #expect(first.glow.flash > 0.3 && rest.glow.flash < 0.05)
        #expect(first.glow.strike == calm.glow.strike + 1 && second.glow.strike == rest.glow.strike + 1)
    }

    /// Код для видеочипа собирается уже на телефоне, поэтому ошибку в нём обязан поймать тест.
    @Test(arguments: GlowPicture.allCases) func louderSoundShinesBrighter(picture: GlowPicture) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var light: [Int] = []
        for level: Float in [0, 0.9] {
            let renderer = try await GlowRenderer(device: device, picture: picture)
            let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: 240, height: 100, mipmapped: false)
            info.usage = .renderTarget
            info.storageMode = .shared
            let texture = try #require(device.makeTexture(descriptor: info))
            var state = FogState(), sent: (any MTLCommandBuffer)?
            for _ in 0..<90 {
                state.advance(by: 1 / 60, bars: [level], wave: [0, 0], isPlaying: true, calm: false)
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].storeAction = .store
                renderer.draw(state, palette: .matrix, sparks: true, size: SIMD2(240, 100), into: pass) { sent = $0 }
            }
            await sent?.completed()
            var pixels = [UInt8](repeating: 0, count: 240 * 100 * 4)
            texture.getBytes(&pixels, bytesPerRow: 960, from: MTLRegionMake2D(0, 0, 240, 100), mipmapLevel: 0)
            // Считается только зелёный: непрозрачность одинакова всегда.
            light.append(stride(from: 1, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) })
        }
        #expect(light[1] > light[0] * 5 / 4, "\(light)")
    }

    @Test func buttonGoesThroughEveryStyle() {
        var style = AppSettings.ScopeStyle.fog, seen: [AppSettings.ScopeStyle] = []
        for _ in AppSettings.ScopeStyle.allCases { seen.append(style); style = style.next }
        #expect(Set(seen).count == AppSettings.ScopeStyle.allCases.count && style == .fog)
    }

    /// Убранный вид мог остаться в настройках телефона.
    @Test func removedStyleFallsBackToFog() throws {
        let saved = Data(#"{"scopeStyle":"cloud","hideShorts":true}"#.utf8)
        #expect(try JSONDecoder().decode(AppSettings.self, from: saved).scopeStyle == .fog)
    }
}
