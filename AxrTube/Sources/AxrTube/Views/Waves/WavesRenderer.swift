import Metal

/// Рисует «Волны 3D»: сначала свет поверхности со сглаженными краями, затем цвета темы.
@MainActor
final class WavesRenderer: ScopeRenderer {
    /// Столько волн до горизонта и столько клеток поперёк.
    nonisolated static let hills = 24, columns = 128
    private static let sceneFormat = MTLPixelFormat.r16Float, samples = 4

    /// Порядок и размеры полей те же, что у `Waves` в `WavesShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var size: SIMD2<Float>
        var time: Float, level: Float, presence: Float, shift: Float, energy: Float, flash: Float, flight: Float, drift: Float
        var roll: Float, yaw: Float, side: Float, height: Float, pitch: Float
    }

    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let sky: any MTLRenderPipelineState, surface: any MTLRenderPipelineState, tone: any MTLRenderPipelineState
    private var rough: (any MTLTexture)?, scene: (any MTLTexture)?
    private var waves = WavesState()

    init(device: any MTLDevice) async throws {
        let library = try await device.makeLibrary(source: WavesShader.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, onScene: Bool) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            let target = setup.colorAttachments[0]
            target?.pixelFormat = onScene ? Self.sceneFormat : FogRenderer.pixelFormat
            if onScene {
                setup.rasterSampleCount = Self.samples
                // Поверхность закрывает дальнее, сияние (непрозрачность 0) прибавляет свет.
                target?.isBlendingEnabled = true
                target?.sourceRGBBlendFactor = .one
                target?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            }
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        sky = try await pipeline("wavesSky", "wavesSkyColor", onScene: true)
        surface = try await pipeline("wavesHill", "wavesHillColor", onScene: true)
        tone = try await pipeline("wavesCorner", "wavesTone", onScene: false)
        guard let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        (self.device, self.queue) = (device, queue)
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        waves.advance(state)
        guard size.x >= 1, size.y >= 1 else { return }
        prepareScene(size)
        guard let scene, let buffer = queue.makeCommandBuffer() else { return }
        let c = palette.colors
        // Большие числа во `Float` теряют дробную часть, поэтому счётчики идут по кругу.
        func wrap(_ value: Double, _ limit: Double) -> Float { Float(value.truncatingRemainder(dividingBy: limit)) }
        // При «Уменьшении движения» камера почти не кренится.
        let path = waves.path, sway: Float = sparks ? 1 : 0.12
        var uniforms = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), size: size, time: wrap(state.time, 3600),
                                level: state.level * state.presence, presence: state.presence, shift: waves.shift, energy: waves.energy,
                                flash: sparks ? waves.flash : 0, flight: wrap(waves.flight, 997), drift: wrap(waves.flight * 0.35, 3600),
                                roll: path.roll * sway, yaw: path.yaw * sway, side: path.side * sway,
                                height: 1 + (path.height - 1) * sway, pitch: path.pitch * sway)
        paintScene(&uniforms, state, in: buffer)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(tone)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(scene, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }

    private func paintScene(_ uniforms: inout Uniforms, _ state: FogState, in buffer: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = rough
        pass.colorAttachments[0].resolveTexture = scene
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setVertexBytes(waves.history, length: waves.history.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setVertexBytes(state.waves, length: FogState.waveCount * MemoryLayout<Float>.stride, index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setRenderPipelineState(sky)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 82, instanceCount: 16)
        encoder.setRenderPipelineState(surface)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: (Self.columns + 1) * 2, instanceCount: Self.hills * 9)
        encoder.endEncoding()
    }

    /// Сглаживаемый черновик живёт только внутри видеочипа и памяти не занимает.
    private func prepareScene(_ size: SIMD2<Float>) {
        let width = Int(size.x), height = Int(size.y)
        guard scene?.width != width || scene?.height != height else { return }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.sceneFormat, width: width, height: height, mipmapped: false)
        info.usage = [.renderTarget, .shaderRead]
        info.storageMode = .private
        scene = device.makeTexture(descriptor: info)
        (info.textureType, info.sampleCount, info.usage) = (.type2DMultisample, Self.samples, .renderTarget)
        info.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        rough = device.makeTexture(descriptor: info)
    }
}
