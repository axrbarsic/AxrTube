import Metal

/// Двигает искры и рисует «Море слов». Каждая искра считается видеочипом, процессор передаёт только голос.
@MainActor
final class SeaRenderer {
    nonisolated static let waterColumns = 150, waterRows = 120
    private static let sceneFormat = MTLPixelFormat.r16Float
    private static let longestStep = 1.0 / 110

    /// Порядок и размеры полей те же, что у `Sea` в `SeaShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var touch = SIMD3<Float>()
        var window = SIMD2<Float>()
        var time: Float = 0, dt: Float = 0, level: Float = 0, hit: Float = 0, energy: Float = 0, shift: Float = 0, yaw: Float = 0, roll: Float = 0
        var bob: Float = 0, horizon: Float = 0, deck: Float = 0, away: Float = 0, spark: Float = 0, flight: Float = 0, thick: Float = 0
    }

    private struct Flock { var age: Float, fallen: Float, word: Float, words: Float }
    private struct Spark { var place = SIMD4<Float>(), speed = SIMD4<Float>() }

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let flying: any MTLComputePipelineState
    private let sky: any MTLRenderPipelineState, water: any MTLRenderPipelineState
    private let dots: any MTLRenderPipelineState, tone: any MTLRenderPipelineState
    private let sparks: [any MTLBuffer]
    private var texts: [(any MTLBuffer)?] = [nil, nil]
    private var centers: [[SIMD4<Float>]] = [[], []]
    private var thick: Float = 8
    private var scene: (any MTLTexture)?
    private var waves = WavesState()

    init(device: any MTLDevice) async throws {
        let library = try await device.makeLibrary(source: SeaShader.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            let target = setup.colorAttachments[0]
            target?.pixelFormat = format
            // Искры складывают свет, а не закрывают друг друга.
            target?.isBlendingEnabled = format == Self.sceneFormat
            target?.destinationRGBBlendFactor = .one
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        guard let fly = library.makeFunction(name: "seaFly"), let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        flying = try await device.makeComputePipelineState(function: fly)
        sky = try await pipeline("seaSky", "seaAir", Self.sceneFormat)
        water = try await pipeline("seaWater", "seaDot", Self.sceneFormat)
        dots = try await pipeline("seaSpark", "seaStreak", Self.sceneFormat)
        tone = try await pipeline("seaCorner", "seaTone", FogRenderer.pixelFormat)
        // Сначала искры рассыпаны по воде и ждут первой фразы.
        let asleep = (0..<SeaText.sparkCount).map { _ in Spark(place: SIMD4(.random(in: -260...260), -4000, .random(in: -120...300), 0)) }
        sparks = (0..<2).compactMap { _ in
            device.makeBuffer(bytes: asleep, length: asleep.count * MemoryLayout<Spark>.stride, options: .storageModeShared)
        }
        guard sparks.count == 2 else { throw CocoaError(.featureUnsupported) }
        (self.device, self.queue) = (device, queue)
    }

    /// Где сейчас искры стаи: для проверок.
    func places(_ flock: Int) -> [SIMD4<Float>] {
        let list = sparks[flock].contents().bindMemory(to: Spark.self, capacity: SeaText.sparkCount)
        return (0..<SeaText.sparkCount).map { list[$0].place }
    }

    func show(_ text: SeaText, as flock: Int) {
        texts[flock] = device.makeBuffer(bytes: text.sparks, length: text.sparks.count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared)
        (centers[flock], thick) = (text.centers, text.depth)
    }

    func draw(_ sea: SeaState, voice fog: FogState, palette: FogPalette, scene place: SeaScene, pixels: SIMD2<Int>,
              into pass: MTLRenderPassDescriptor, finish: (any MTLCommandBuffer) -> Void) {
        waves.advance(fog)
        prepareScene(pixels)
        guard let scene, let buffer = queue.makeCommandBuffer() else { return }
        var s = uniforms(sea, fog, palette, place), scale = Float(pixels.x) / max(place.window.x, 1)
        fly(&s, sea, fog, in: buffer)

        let light = MTLRenderPassDescriptor()
        light.colorAttachments[0].texture = scene
        light.colorAttachments[0].loadAction = .clear
        light.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: light) else { return }
        encoder.setVertexBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setRenderPipelineState(sky)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 50, instanceCount: 20)
        encoder.setRenderPipelineState(water)
        encoder.setVertexBytes(waves.history, length: waves.history.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setVertexBytes(&scale, length: MemoryLayout<Float>.stride, index: 2)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.waterColumns * Self.waterRows)
        encoder.setRenderPipelineState(dots)
        encoder.setVertexBytes(waves.history, length: waves.history.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setVertexBytes(&scale, length: MemoryLayout<Float>.stride, index: 3)
        for flock in 0..<2 where texts[flock] != nil {
            encoder.setVertexBuffer(sparks[flock], offset: 0, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: SeaText.sparkCount, instanceCount: 2)
        }
        encoder.endEncoding()
        if let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: scene)
            blit.endEncoding()
        }
        guard let last = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        last.setRenderPipelineState(tone)
        last.setFragmentBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        last.setFragmentTexture(scene, index: 0)
        last.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        last.endEncoding()
        finish(buffer)
        buffer.commit()
    }

    private func uniforms(_ sea: SeaState, _ fog: FogState, _ palette: FogPalette, _ place: SeaScene) -> Uniforms {
        let c = palette.colors, path = waves.path
        var s = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), touch: sea.touch, window: place.window)
        s.time = Float(sea.time.truncatingRemainder(dividingBy: 3600))
        s.dt = Float(sea.step) / Float(Self.passes(sea.step))
        (s.level, s.hit, s.energy, s.shift) = (fog.level * fog.presence, fog.hit * fog.presence, waves.energy, waves.shift)
        (s.yaw, s.roll, s.bob) = (path.yaw * 1.5, path.roll * 0.28, (1 - path.height) * place.deck * 0.5)
        (s.horizon, s.deck, s.away, s.spark, s.thick) = (place.horizon, place.deck, place.distance, place.spark, thick)
        s.flight = Float((waves.flight * Double(place.deck) * 0.55).truncatingRemainder(dividingBy: Double(place.deck) * 200))
        return s
    }

    private static func passes(_ step: Double) -> Int { max(1, Int((step / longestStep).rounded(.up))) }

    private func fly(_ s: inout Uniforms, _ sea: SeaState, _ fog: FogState, in buffer: any MTLCommandBuffer) {
        guard s.dt > 0, let encoder = buffer.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(flying)
        encoder.setBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setBytes(waves.history, length: waves.history.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setBytes(fog.waves, length: FogState.waveCount * MemoryLayout<Float>.stride, index: 3)
        for index in 0..<2 {
            guard let text = texts[index] else { continue }
            let state = sea.flocks[index]
            var flock = Flock(age: state.age, fallen: state.fallen, word: state.word, words: Float(centers[index].count))
            encoder.setBytes(&flock, length: MemoryLayout<Flock>.stride, index: 1)
            encoder.setBytes(centers[index], length: centers[index].count * MemoryLayout<SIMD4<Float>>.stride, index: 4)
            encoder.setBuffer(text, offset: 0, index: 5)
            encoder.setBuffer(sparks[index], offset: 0, index: 6)
            for _ in 0..<Self.passes(sea.step) {
                encoder.dispatchThreads(MTLSize(width: SeaText.sparkCount, height: 1, depth: 1),
                                        threadsPerThreadgroup: MTLSize(width: flying.threadExecutionWidth, height: 1, depth: 1))
            }
        }
        encoder.endEncoding()
    }

    private func prepareScene(_ size: SIMD2<Int>) {
        guard size.x > 0, size.y > 0, scene?.width != size.x || scene?.height != size.y else { return }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.sceneFormat, width: size.x, height: size.y, mipmapped: true)
        info.usage = [.renderTarget, .shaderRead]
        info.storageMode = .private
        scene = device.makeTexture(descriptor: info)
    }
}
