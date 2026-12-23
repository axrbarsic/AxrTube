import Metal

/// Рисует «Волны 3D»: высоты местности, освещённый рельеф, искры на нём, затем цвета темы.
@MainActor
final class WavesRenderer: ScopeRenderer {
    /// Сетка местности: рядов до горизонта и точек поперёк.
    nonisolated static let rows = 190, columns = 240
    nonisolated static let sparkCount = 98_304
    /// Через столько пути узор камней замыкается в круг: большие числа во `Float` теряют дробную часть.
    nonisolated static let lap = 1024
    private static let sceneFormat = MTLPixelFormat.r16Float, depthFormat = MTLPixelFormat.depth32Float, samples = 4

    /// Порядок и размеры полей те же, что у `Flight` в `CanyonGround`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var eye: SIMD3<Float>
        var size: SIMD2<Float>
        var yaw: Float, pitch: Float, roll: Float, time: Float, level: Float, presence: Float, shift: Float, energy: Float, flash: Float, sparks: Float
    }

    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let rise: any MTLComputePipelineState
    private let sky: any MTLRenderPipelineState, surface: any MTLRenderPipelineState
    private let dots: any MTLRenderPipelineState, tone: any MTLRenderPipelineState
    private let nearer: any MTLDepthStencilState, behind: any MTLDepthStencilState
    private let grid: any MTLBuffer
    private var rough: (any MTLTexture)?, depth: (any MTLTexture)?, scene: (any MTLTexture)?
    private var waves = WavesState()
    private var flight = CanyonFlight(), isCalm = false

    init(device: any MTLDevice) async throws {
        let library = try await device.makeLibrary(source: WavesShader.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, onScene: Bool = true) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            let target = setup.colorAttachments[0]
            target?.pixelFormat = onScene ? Self.sceneFormat : FogRenderer.pixelFormat
            if onScene {
                setup.rasterSampleCount = Self.samples
                setup.depthAttachmentPixelFormat = Self.depthFormat
                // Рельеф закрывает небо, искры (непрозрачность 0) прибавляют свет.
                target?.isBlendingEnabled = true
                target?.sourceRGBBlendFactor = .one
                target?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            }
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        func compare(writes: Bool) -> (any MTLDepthStencilState)? {
            let setup = MTLDepthStencilDescriptor()
            setup.depthCompareFunction = .lessEqual
            setup.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: setup)
        }
        sky = try await pipeline("wavesSky", "wavesSkyColor")
        surface = try await pipeline("wavesRock", "wavesRockColor")
        dots = try await pipeline("wavesSpark", "wavesDot")
        tone = try await pipeline("wavesCorner", "wavesTone", onScene: false)
        guard let function = library.makeFunction(name: "canyonRise"), let queue = device.makeCommandQueue(),
              let nearer = compare(writes: true), let behind = compare(writes: false),
              let grid = device.makeBuffer(length: Self.rows * Self.columns * MemoryLayout<SIMD4<Float>>.stride, options: .storageModePrivate)
        else { throw CocoaError(.featureUnsupported) }
        rise = try await device.makeComputePipelineState(function: function)
        (self.device, self.queue, self.nearer, self.behind, self.grid) = (device, queue, nearer, behind, grid)
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        waves.advance(state)
        if isCalm == sparks { (isCalm, flight) = (!sparks, CanyonFlight(calm: !sparks)) }
        flight.advance(by: state.step * Double(state.presence), energy: Double(waves.energy), flash: Double(waves.flash))
        guard size.x >= 1, size.y >= 1 else { return }
        prepareScene(size)
        guard let scene, let buffer = queue.makeCommandBuffer() else { return }
        let c = palette.colors, along = Float(flight.z.truncatingRemainder(dividingBy: Double(Self.lap)))
        var uniforms = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), eye: SIMD3(Float(flight.x), Float(flight.y), along), size: size,
                                yaw: Float(flight.yaw), pitch: Float(flight.pitch), roll: Float(flight.roll),
                                time: Float(state.time.truncatingRemainder(dividingBy: 3600)), level: state.level * state.presence,
                                presence: state.presence, shift: waves.shift, energy: waves.energy, flash: sparks ? waves.flash : 0,
                                sparks: 0.35 + 0.65 * state.presence)
        paintScene(&uniforms, in: buffer)
        if let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: scene)
            blit.endEncoding()
        }
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(tone)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(scene, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }

    private func paintScene(_ uniforms: inout Uniforms, in buffer: any MTLCommandBuffer) {
        let length = MemoryLayout<Uniforms>.stride, heard = waves.history.count * MemoryLayout<Float>.stride
        let marks = flight.marks, marked = marks.count * MemoryLayout<SIMD2<Float>>.stride
        guard let ground = buffer.makeComputeCommandEncoder() else { return }
        ground.setComputePipelineState(rise)
        ground.setBytes(&uniforms, length: length, index: 0)
        ground.setBytes(waves.history, length: heard, index: 1)
        ground.setBytes(marks, length: marked, index: 2)
        ground.setBuffer(grid, offset: 0, index: 3)
        ground.dispatchThreads(MTLSize(width: Self.columns, height: Self.rows, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        ground.endEncoding()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = rough
        pass.colorAttachments[0].resolveTexture = scene
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.setDepthStencilState(behind)
        encoder.setRenderPipelineState(sky)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 82, instanceCount: 24)
        // Ближние ряды рисуются первыми, поэтому закрытое ими видеочип не раскрашивает.
        encoder.setDepthStencilState(nearer)
        encoder.setRenderPipelineState(surface)
        encoder.setVertexBuffer(grid, offset: 0, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.columns * 2, instanceCount: Self.rows - 1)
        encoder.setDepthStencilState(behind)
        encoder.setRenderPipelineState(dots)
        encoder.setVertexBytes(waves.history, length: heard, index: 1)
        encoder.setVertexBytes(marks, length: marked, index: 2)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.sparkCount)
        encoder.endEncoding()
    }

    /// Сглаживаемый черновик и глубина живут только внутри видеочипа и памяти не занимают.
    private func prepareScene(_ size: SIMD2<Float>) {
        let width = Int(size.x), height = Int(size.y)
        guard scene?.width != width || scene?.height != height else { return }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.sceneFormat, width: width, height: height, mipmapped: true)
        info.usage = [.renderTarget, .shaderRead]
        info.storageMode = .private
        scene = device.makeTexture(descriptor: info)
        (info.textureType, info.sampleCount, info.usage, info.mipmapLevelCount) = (.type2DMultisample, Self.samples, .renderTarget, 1)
        info.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        rough = device.makeTexture(descriptor: info)
        info.pixelFormat = Self.depthFormat
        depth = device.makeTexture(descriptor: info)
    }
}
