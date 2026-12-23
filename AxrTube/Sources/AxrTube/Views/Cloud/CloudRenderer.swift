import Metal

/// Рисует облако: небо, мягкое тело, поверх него буквы от дальних к ближним.
@MainActor
final class CloudRenderer: ScopeRenderer {
    private static let letterCount = 42_000

    /// Порядок и размеры полей те же, что у `Cloud` в `CloudShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var bolt: SIMD4<Float>
        var size: SIMD2<Float>
        var time: Float, drift: Float, shift: Float, level: Float, energy: Float, flash: Float, presence: Float
    }

    /// Порядок полей тот же, что у `Letter` в `CloudShader`.
    private struct Letter { var place, face, nature: SIMD4<Float> }

    private let queue: any MTLCommandQueue
    private let sky, haze, ink, glow: any MTLRenderPipelineState
    private let atlas: any MTLTexture
    private let letters, puffs: any MTLBuffer
    private var cloud = CloudState()

    init(device: any MTLDevice) async throws {
        let library = try await device.makeLibrary(source: CloudShader.source, options: nil)
        let shape = CloudShape.puffs
        guard let queue = device.makeCommandQueue(), let atlas = GlyphAtlas.make(device: device, queue: queue),
              let puffs = device.makeBuffer(bytes: shape, length: shape.count * MemoryLayout<CloudShape.Puff>.stride) else {
            throw CocoaError(.featureUnsupported)
        }
        func pipeline(_ vertex: String, _ fragment: String, blends: Bool) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            setup.inputPrimitiveTopology = blends ? .point : .triangle
            let color = setup.colorAttachments[0]!
            color.pixelFormat = FogRenderer.pixelFormat
            color.isBlendingEnabled = blends
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        sky = try await pipeline("cloudCorner", "cloudSky", blends: false)
        haze = try await pipeline("cloudHaze", "cloudHazeColor", blends: true)
        ink = try await pipeline("cloudLetter", "cloudInk", blends: true)
        glow = try await pipeline("cloudHaze", "cloudGlow", blends: true)
        letters = try await Self.grow(library, device: device, queue: queue, puffs: puffs, count: shape.count)
        (self.queue, self.atlas, self.puffs) = (queue, atlas, puffs)
    }

    /// Буквы рассаживает видеочип, затем они один раз ложатся от дальних к ближним: камера ходит мало, порядок держится.
    private static func grow(_ library: any MTLLibrary, device: any MTLDevice, queue: any MTLCommandQueue,
                             puffs: any MTLBuffer, count: Int) async throws -> any MTLBuffer {
        guard let kernel = library.makeFunction(name: "cloudGrow"),
              let letters = device.makeBuffer(length: letterCount * MemoryLayout<Letter>.stride, options: .storageModeShared),
              let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else {
            throw CocoaError(.featureUnsupported)
        }
        let pipeline = try await device.makeComputePipelineState(function: kernel)
        var amount = UInt32(count)
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(letters, offset: 0, index: 0)
        encoder.setBuffer(puffs, offset: 0, index: 1)
        encoder.setBytes(&amount, length: 4, index: 2)
        encoder.dispatchThreads(MTLSize(width: letterCount, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
        encoder.endEncoding()
        let isGrown = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            buffer.addCompletedHandler { @Sendable in done.resume(returning: $0.status == .completed) }
            buffer.commit()
        }
        guard isGrown else { throw CocoaError(.featureUnsupported) }
        let list = UnsafeMutableBufferPointer(start: letters.contents().bindMemory(to: Letter.self, capacity: letterCount), count: letterCount)
        let sorted = await Task.detached { [copy = Array(list)] in copy.sorted { $0.place.z > $1.place.z } }.value
        _ = list.update(fromContentsOf: sorted)
        return letters
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        guard size.x > 0, size.y > 0, let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        cloud.advance(state)
        let c = palette.colors, turn = Float(cloud.strike)
        // Большие числа во `Float` теряют дробную часть, поэтому время идёт по кругу.
        var uniforms = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]),
                                bolt: SIMD4(sin(turn * 2.4) * 0.7, 0.02 + 0.16 * cos(turn * 1.7), -0.18, 0), size: size,
                                time: Float(state.time.truncatingRemainder(dividingBy: 3600)),
                                drift: Float(cloud.drift.truncatingRemainder(dividingBy: 200 * .pi)), shift: cloud.shift,
                                level: state.level, energy: cloud.energy, flash: cloud.flash, presence: state.presence)
        let length = MemoryLayout<Uniforms>.stride
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.setVertexBytes(cloud.voice, length: cloud.voice.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setRenderPipelineState(sky)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(haze)
        encoder.setVertexBuffer(puffs, offset: 0, index: 2)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: CloudShape.puffs.count)
        encoder.setRenderPipelineState(ink)
        encoder.setVertexBuffer(letters, offset: 0, index: 2)
        encoder.setFragmentTexture(atlas, index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.letterCount)
        encoder.setRenderPipelineState(glow)
        encoder.setVertexBuffer(puffs, offset: 0, index: 2)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: CloudShape.puffs.count)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }
}
