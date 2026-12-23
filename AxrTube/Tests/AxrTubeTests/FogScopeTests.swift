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

    @Test func hearsLoudnessAndSettlesOnPause() {
        #expect(FogState().isSettled)
        let loud = played(2), quiet = played(2, level: 0.2), paused = played(2, then: 1)
        #expect(loud.presence > 0.98 && !loud.isSettled)
        #expect(abs(loud.level - 0.8) < 0.01 && quiet.level < loud.level)
        #expect(paused.presence < loud.presence && !paused.isSettled)
        #expect(played(2, then: 6).isSettled)
    }

    /// Только последние мгновения: иначе туман отставал бы от звука.
    @Test func reactsAtOnceToHitAndSilence() {
        var state = played(2, level: 0.2)
        #expect(state.hit == 0 && abs(state.surge) < 0.1)
        let history = [Float](repeating: 0.2, count: 53)
        for _ in 0..<2 { state.advance(by: 1 / 60, bars: history + [1, 1, 1], wave: [0, 0], isPlaying: true, calm: false) }
        #expect(state.level > 0.5 && state.hit > 0.4 && state.surge > 1)
        for _ in 0..<12 { state.advance(by: 1 / 60, bars: history + [0, 0, 0], wave: [0, 0], isPlaying: true, calm: false) }
        #expect(state.level < 0.25 && state.hit == 0 && state.surge < 0)
    }

    @Test func beamLeavesFadingTrailAndPushes() {
        var state = played(1, level: 0.8)
        #expect(state.waves.count == FogState.waveCount * FogState.trailCount)
        #expect(state.pushes.allSatisfy { abs($0) < 0.001 })
        for _ in 0..<2 { state.advance(by: 1 / 30, bars: [0.8, 0.8], wave: [-0.4, -0.4], isPlaying: true, calm: false) }
        #expect(state.waves[0] < 0 && state.pushes[0] < 0)
        #expect(state.waves[FogState.waveCount * (FogState.trailCount - 1)] > 0.39)
    }

    @Test func resamplesAnyLength() {
        #expect(FogState.resample([], to: 3) == [0, 0, 0])
        #expect(FogState.resample([2], to: 3) == [2, 2, 2])
        #expect(FogState.resample([0, 1], to: 3) == [0, 0.5, 1])
    }

    /// Код для видеочипа собирается уже на телефоне, поэтому ошибку в нём обязан поймать тест.
    /// Луч гасится перед снимком: остаётся один дым, сверху и снизу отдельно.
    private func smoke(level: Float, wave: Float) async throws -> (above: Int, below: Int)? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = try await FogRenderer(device: device)
        let side = 96, info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: side, height: side, mipmapped: false)
        info.usage = .renderTarget
        info.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: info))
        var state = FogState(), sent: (any MTLCommandBuffer)?
        for frame in 0..<45 {
            state.advance(by: 1 / 60, bars: [level, level, level], wave: frame < 40 ? [wave, wave] : [0, 0], isPlaying: true, calm: false)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].storeAction = .store
            renderer.draw(state, palette: .matrix, sparks: false, size: SIMD2(96, 96), into: pass) { sent = $0 }
        }
        await sent?.completed()
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        texture.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        let third = side * side * 4 / 3
        return (pixels[..<third].reduce(0) { $0 + Int($1) }, pixels[(2 * third)...].reduce(0) { $0 + Int($1) })
    }

    @Test func louderSoundSpreadsMoreSmoke() async throws {
        guard let quiet = try await smoke(level: 0.1, wave: 0), let loud = try await smoke(level: 1, wave: 0) else { return }
        #expect(loud.above + loud.below > quiet.above + quiet.below)
    }

    @Test func beamThrowsSmokeToItsSide() async throws {
        guard let up = try await smoke(level: 0.8, wave: 0.6), let down = try await smoke(level: 0.8, wave: -0.6) else { return }
        #expect(up.above > up.below && down.below > down.above)
    }

    @Test func styleIsSavedAndFogIsDefault() throws {
        var settings = AppSettings()
        #expect(settings.scopeStyle == .fog)
        settings.scopeStyle = .beam
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).scopeStyle == .beam)
    }
}
