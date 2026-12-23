import Metal

/// Рисует облако символов. Все места и движение считает видеочип, процессор передаёт только звук.
@MainActor
final class CloudRenderer: ScopeRenderer {
    /// Столько символов лежит в глубине облака. Видна обычно треть.
    private static let count = 22_000

    /// Порядок и размеры полей те же, что у `Cloud` в `CloudShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var blasts = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
        var powers = SIMD4<Float>()
        var size: SIMD2<Float>
        var time: Float, phase: Float, lap: Float, level: Float, hit: Float, hiss: Float, flicker: Float, presence: Float, energy: Float
        var count: Int32
    }

    private let queue: any MTLCommandQueue
    private let sky, glyphs: any MTLRenderPipelineState
    private let atlas: any MTLTexture
    private(set) var cloud = CloudState()

    init(device: any MTLDevice) async throws {
        let library = try await device.makeLibrary(source: CloudShader.source, options: nil)
        guard let queue = device.makeCommandQueue(), let atlas = GlyphAtlas.make(device: device, queue: queue) else {
            throw CocoaError(.featureUnsupported)
        }
        func pipeline(_ vertex: String, _ fragment: String, blends: Bool) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            if let target = setup.colorAttachments[0] {
                target.pixelFormat = FogRenderer.pixelFormat
                target.isBlendingEnabled = blends
                (target.sourceRGBBlendFactor, target.sourceAlphaBlendFactor) = (.one, .one)
                (target.destinationRGBBlendFactor, target.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
            }
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        sky = try await pipeline("cloudCorner", "cloudSky", blends: false)
        glyphs = try await pipeline("cloudGlyph", "cloudInk", blends: true)
        (self.queue, self.atlas) = (queue, atlas)
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        guard size.x > 0, size.y > 0, let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        cloud.advance(state)
        var uniforms = uniforms(state, palette, size)
        let length = MemoryLayout<Uniforms>.stride
        encoder.setRenderPipelineState(sky)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(glyphs)
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setVertexBytes(cloud.heard, length: cloud.heard.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setVertexBytes(state.waves, length: state.waves.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setFragmentTexture(atlas, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: Self.count)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }

    private func uniforms(_ state: FogState, _ palette: FogPalette, _ size: SIMD2<Float>) -> Uniforms {
        let c = palette.colors, lap = cloud.travel.rounded(.down)
        var places = [SIMD4<Float>](repeating: SIMD4(0, 0, 100, 0), count: CloudState.blastCount), powers = SIMD4<Float>()
        for (index, blast) in cloud.blasts.enumerated() {
            places[index] = SIMD4(blast.x, blast.y, Float((blast.z - cloud.travel) * CloudState.depth), Float(blast.age * 2.6))
            powers[index] = blast.power * Float(exp(-blast.age * 3.4))
        }
        // Большие числа во `Float` теряют дробную часть, поэтому счёт кругов и время идут по кругу.
        return Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), blasts: (places[0], places[1], places[2], places[3]), powers: powers,
                        size: size, time: Float(state.time.truncatingRemainder(dividingBy: 3600)), phase: Float(cloud.travel - lap),
                        lap: Float(lap.truncatingRemainder(dividingBy: 64)), level: state.level, hit: state.hit, hiss: cloud.hiss,
                        flicker: Float(cloud.flicker.truncatingRemainder(dividingBy: 512)), presence: state.presence,
                        energy: cloud.energy, count: Int32(Self.count))
    }
}
