import Foundation
import Metal
import Testing
@testable import AxrModels
@testable import AxrTube

@Suite("Туманный осциллограф") @MainActor struct FogScopeTests {
    private func played(_ seconds: Double, level: Float = 0.8, then pause: Double = 0) -> FogState {
        var state = FogState()
        for frame in 0..<Int((seconds + pause) * 30) {
            state.advance(by: 1 / 30, bars: Array(repeating: level, count: 56), wave: Array(repeating: level / 2, count: 200),
                          isPlaying: Double(frame) / 30 < seconds, calm: false)
        }
        return state
    }

    @Test func thickensWithSoundAndSettlesOnPause() {
        #expect(FogState().isSettled)
        let loud = played(2), quiet = played(2, level: 0.2), paused = played(2, then: 1)
        #expect(loud.presence > 0.98 && !loud.isSettled)
        #expect(abs(loud.energy - 0.8) < 0.01 && quiet.energy < loud.energy)
        #expect(paused.presence < loud.presence && !paused.isSettled)
        #expect(played(2, then: 6).isSettled)
    }

    @Test func beamLeavesFadingTrail() {
        var state = played(1, level: 0.8)
        #expect(state.waves.count == FogState.waveCount * FogState.trailCount)
        for _ in 0..<2 { state.advance(by: 1 / 30, bars: [0.8, 0.8], wave: [-0.4, -0.4], isPlaying: true, calm: false) }
        #expect(state.waves[0] < 0)
        #expect(state.waves[FogState.waveCount * (FogState.trailCount - 1)] > 0.39)
    }

    @Test func resamplesAnyLength() {
        #expect(FogState.resample([], to: 3) == [0, 0, 0])
        #expect(FogState.resample([2], to: 3) == [2, 2, 2])
        #expect(FogState.resample([0, 1], to: 3) == [0, 0.5, 1])
    }

    /// Код для видеочипа собирается уже на телефоне, поэтому ошибку в нём обязан поймать тест.
    @Test func drawsBrighterFogForLouderSound() async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try await FogRenderer(device: device)
        func light(_ state: FogState) throws -> Int {
            let side = 64, info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: side, height: side, mipmapped: false)
            info.usage = .renderTarget
            info.storageMode = .shared
            let texture = try #require(device.makeTexture(descriptor: info)), pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].storeAction = .store
            var sent: (any MTLCommandBuffer)?
            renderer.draw(state, palette: .matrix, sparks: true, size: SIMD2(64, 64), into: pass) { sent = $0 }
            sent?.waitUntilCompleted()
            var pixels = [UInt8](repeating: 0, count: side * side * 4)
            texture.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            return pixels.reduce(0) { $0 + Int($1) }
        }
        let silence = try light(FogState()), quiet = try light(played(2, level: 0.2)), loud = try light(played(2))
        #expect(silence < quiet && quiet < loud)
    }

    @Test func styleIsSavedAndFogIsDefault() throws {
        var settings = AppSettings()
        #expect(settings.scopeStyle == .fog)
        settings.scopeStyle = .beam
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).scopeStyle == .beam)
    }
}
