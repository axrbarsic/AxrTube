import Metal

/// Живые картинки осциллографа на основе тумана.
enum GlowPicture: CaseIterable, Sendable { case eclipse, aurora, ridges }

/// Рисует одну из живых картинок: вся она считается видеочипом, процессор передаёт только услышанное.
@MainActor
final class GlowRenderer: ScopeRenderer {
    /// Порядок и размеры полей те же, что у `Glow` в `GlowShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var size: SIMD2<Float>
        var time: Float, level: Float, presence: Float, shift: Float, energy: Float, flash: Float, strike: Float, drift: Float, born: Float
    }

    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private var glow = GlowState()

    init(device: any MTLDevice, picture: GlowPicture) async throws {
        let library = try await device.makeLibrary(source: GlowShader.source(picture), options: nil)
        let setup = MTLRenderPipelineDescriptor()
        setup.vertexFunction = library.makeFunction(name: "glowCorner")
        setup.fragmentFunction = library.makeFunction(name: "glowColor")
        setup.colorAttachments[0].pixelFormat = FogRenderer.pixelFormat
        pipeline = try await device.makeRenderPipelineState(descriptor: setup)
        guard let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        self.queue = queue
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        glow.advance(state)
        guard size.x > 0, size.y > 0, let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let c = palette.colors
        // Большие числа во `Float` теряют дробную часть, поэтому счётчики идут по кругу.
        func wrap(_ value: Double, _ limit: Double) -> Float { Float(value.truncatingRemainder(dividingBy: limit)) }
        var uniforms = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), size: size, time: wrap(state.time, 3600), level: state.level * state.presence,
                                presence: state.presence, shift: glow.shift, energy: glow.energy, flash: sparks ? glow.flash : 0,
                                strike: Float(glow.strike % 1000), drift: wrap(glow.drift, 3600), born: wrap(glow.born, 997))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(glow.voice, length: glow.voice.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setFragmentBytes(state.waves, length: FogState.waveCount * MemoryLayout<Float>.stride, index: 2)
        encoder.setFragmentBytes(glow.ridges, length: glow.ridges.count * MemoryLayout<Float>.stride, index: 3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }
}
