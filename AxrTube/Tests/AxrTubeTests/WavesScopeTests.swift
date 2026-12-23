import Foundation
import Metal
import Testing
@testable import AxrModels
@testable import AxrStreaming
@testable import AxrTube

@Suite("Волны 3D") @MainActor struct WavesScopeTests {
    private struct Ear {
        var fog = FogState(), waves = WavesState()

        func after(_ seconds: Double, level: Float, band: Int? = nil) -> Ear {
            var ear = self
            let bands = (0..<WavesState.bandCount).map { $0 == band ? Float(0.8) : 0.1 }
            for _ in 0..<Int(seconds * 120) {
                ear.fog.advance(by: 1 / 120, bars: [level], wave: [0, 0], bands: bands, isPlaying: true, calm: false)
                ear.waves.advance(ear.fog)
            }
            return ear
        }
    }

    private func tone(_ frequency: Double, rate: Double = 44_100, loud: Double = 0.5) -> [Float] {
        (0..<AudioSpectrum.window).map { Float(sin(Double($0) / rate * frequency * 2 * .pi) * loud) }
    }

    @Test func eachToneRaisesItsOwnBand() throws {
        let spectrum = try #require(AudioSpectrum(sampleRate: 44_100))
        let peaks = try [120.0, 500, 2000, 7000].map { frequency in
            let bands = spectrum.bands(of: tone(frequency))
            #expect(bands.count == AudioSpectrum.bandCount && bands.allSatisfy { (0...1).contains($0) })
            return try #require(bands.indices.max { bands[$0] < bands[$1] })
        }
        #expect(peaks == peaks.sorted() && Set(peaks).count == 4, "\(peaks)")
        #expect(peaks[0] < 5 && peaks[3] > 19, "\(peaks)")
    }

    @Test func silenceAndShortPiecesAreFlat() throws {
        let spectrum = try #require(AudioSpectrum(sampleRate: 48_000))
        #expect(spectrum.bands(of: [Float](repeating: 0, count: 1024)).allSatisfy { $0 < 0.3 })
        #expect(spectrum.bands(of: [Float]()).count == AudioSpectrum.bandCount)
        #expect(spectrum.bands(of: [Float.nan, .infinity]).allSatisfy { $0.isFinite })
        #expect(AudioSpectrum.bandCount == WavesState.bandCount)
    }

    /// Звук поднимает свою частоту сразу, потом волна уходит вдаль, а в тишине всё ложится.
    @Test func bandRisesTravelsAndSettles() {
        let word = Ear().after(1, level: 0.1).after(0.3, level: 0.9, band: 7), history = word.waves.history
        #expect(history[7] > 0.5 && history[15] < 0.1)
        let later = word.after(0.7, level: 0.1).waves.history, slot = 17 * WavesState.bandCount
        #expect(later[7] < 0.1 && later[slot + 7] > 0.4)
        #expect(word.after(6, level: 0).waves.history.allSatisfy { $0 < 0.02 })
    }

    @Test func voiceSpeedsUpTheFlight() {
        let quiet = Ear().after(3, level: 0).waves.flight, loud = Ear().after(3, level: 0.9, band: 7).waves.flight
        #expect(quiet > 1 && loud > quiet * 1.6)
    }

    /// Код для видеочипа собирается уже на телефоне, поэтому ошибку в нём обязан поймать тест.
    @Test func louderSoundShinesBrighter() async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var light: [Int] = []
        for level: Float in [0, 0.9] {
            let renderer = try await WavesRenderer(device: device)
            let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: 240, height: 100, mipmapped: false)
            info.usage = .renderTarget
            info.storageMode = .shared
            let texture = try #require(device.makeTexture(descriptor: info))
            var state = FogState(), sent: (any MTLCommandBuffer)?
            let bands = (0..<WavesState.bandCount).map { $0 % 6 == 2 ? level : level * 0.4 }
            for _ in 0..<90 {
                state.advance(by: 1 / 60, bars: [level], wave: [0, 0], bands: bands, isPlaying: true, calm: false)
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

    /// Убранный вид мог остаться в настройках телефона, а «Хребты» должны стать «Волнами 3D».
    @Test(arguments: [("cloud", AppSettings.ScopeStyle.fog), ("eclipse", .fog), ("aurora", .fog), ("ridges", .ridges)])
    func savedStyleSurvives(name: String, style: AppSettings.ScopeStyle) throws {
        let saved = Data(#"{"scopeStyle":"\#(name)","hideShorts":true}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: saved)
        #expect(settings.scopeStyle == style)
    }
}
