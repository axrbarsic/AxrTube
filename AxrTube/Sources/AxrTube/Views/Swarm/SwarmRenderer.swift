import Metal
import simd

/// Рисует «Рой» и его быстрого родственника «Импульс»: двигает частицы видеочипом, оставляет за быстрыми след и переводит свет в цвета темы.
@MainActor
final class SwarmRenderer: ScopeRenderer {
    enum Style { case flow, pulse }
    private static let sceneFormat = MTLPixelFormat.r16Float
    /// За столько секунд след гаснет почти втрое.
    private static let trail = 0.045

    /// Порядок и размеры полей те же, что у `Swarm` в `SwarmShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var turn: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// Поворот прошлого кадра: от него тянется след.
        var turnWas: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var spin: SIMD4<Float>
        var size: SIMD2<Float>
        var time: Float, dt: Float, age: Float, energy: Float, flash: Float, voice: Float, presence: Float
        var sinceShock: Float, shock: Float, distance: Float, keep: Float, contrast: Float
        var share: Float, spread: Float, order: Float, stiffness: Float, damping: Float, swell: Float, shareBefore: Float
        var style: Int32, isNew: Int32
    }

    private let style: Style, count: Int
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let fly: any MTLComputePipelineState
    private let dots: any MTLRenderPipelineState, fade: any MTLRenderPipelineState, tone: any MTLRenderPipelineState
    private let motes: any MTLBuffer
    private var scene: (any MTLTexture)?, last: (any MTLTexture)?
    private var ear = WavesState()
    private var director: SwarmDirector
    /// Часы внутри фигур: в «Импульсе» громкий звук их подгоняет.
    private var clock = 0.0
    private var poseWas: simd_quatd?
    private var isCalm = false, isNew = true, hasTrail = false

    init(device: any MTLDevice, style: Style = .flow, director: SwarmDirector? = nil) async throws {
        let isPulse = style == .pulse
        // В «Импульсе» частицы мельче, зато их больше: фигуры тоньше прорисованы.
        count = isPulse ? 96_000 : 72_000
        self.style = style
        let library = try await device.makeLibrary(source: isPulse ? PulseShader.source : SwarmShader.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat, adds: Bool = false) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            setup.colorAttachments[0].pixelFormat = format
            setup.colorAttachments[0].isBlendingEnabled = adds
            setup.colorAttachments[0].sourceRGBBlendFactor = .one
            setup.colorAttachments[0].destinationRGBBlendFactor = adds ? .one : .zero
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        dots = try await pipeline(isPulse ? "pulseDash" : "swarmSpark", isPulse ? "pulseDot" : "swarmDot", Self.sceneFormat, adds: true)
        fade = try await pipeline("swarmCorner", "swarmTrail", Self.sceneFormat)
        tone = try await pipeline("swarmCorner", "swarmTone", FogRenderer.pixelFormat)
        guard let function = library.makeFunction(name: isPulse ? "pulseFly" : "swarmFly"), let queue = device.makeCommandQueue(),
              let motes = device.makeBuffer(length: count * 3 * MemoryLayout<SIMD4<Float>>.stride, options: .storageModePrivate)
        else { throw CocoaError(.featureUnsupported) }
        fly = try await device.makeComputePipelineState(function: function)
        (self.device, self.queue, self.motes, self.director) = (device, queue, motes, director ?? SwarmDirector(temper: isPulse ? .pulse : .flow))
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        ear.advance(state)
        if isCalm == sparks { (isCalm, director) = (!sparks, SwarmDirector(calm: !sparks, temper: temper(calm: !sparks))) }
        director.advance(by: state.step * Double(state.presence), energy: ear.energy, flash: ear.flash, hit: state.hit * state.presence)
        let rush = temper(calm: isCalm).rush
        clock += state.step * (rush.lowerBound + (rush.upperBound - rush.lowerBound) * Double(ear.energy))
        guard size.x >= 1, size.y >= 1 else { return }
        prepareScene(size)
        guard let scene, let last, let buffer = queue.makeCommandBuffer() else { return }
        var uniforms = uniforms(state, palette, size)
        moveMotes(&uniforms, in: buffer)
        paint(&uniforms, on: scene, over: last, in: buffer)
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
        poseWas = director.pose
        (self.scene, self.last, isNew, hasTrail) = (last, scene, false, true)
    }

    /// «Уменьшение движения» возвращает «Импульсу» спокойный нрав «Роя».
    private func temper(calm: Bool) -> SwarmTemper { style == .pulse && !calm ? .pulse : .flow }

    private func uniforms(_ state: FogState, _ palette: FogPalette, _ size: SIMD2<Float>) -> Uniforms {
        let c = palette.colors, turn = simd_double3x3(director.pose), was = simd_double3x3(poseWas ?? director.pose), act = director.act
        func column(_ v: SIMD3<Double>) -> SIMD4<Float> { SIMD4(SIMD3<Float>(v), 0) }
        return Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), turn: (column(turn.columns.0), column(turn.columns.1), column(turn.columns.2)),
                        turnWas: (column(was.columns.0), column(was.columns.1), column(was.columns.2)),
                        spin: director.spin, size: size, time: Float((style == .pulse ? clock : state.time).truncatingRemainder(dividingBy: 3600)),
                        dt: Float(min(state.step, 1.0 / 40)), age: Float(director.age), energy: ear.energy, flash: ear.flash,
                        voice: state.level * state.presence, presence: state.presence, sinceShock: Float(director.sinceShock),
                        shock: director.shock, distance: Float(director.distance), keep: hasTrail ? Float(exp(-state.step / (style == .pulse ? 0.03 : Self.trail))) : 0,
                        contrast: style == .pulse ? 0.5 : 0, share: act.share, spread: act.spread, order: act.order, stiffness: act.stiffness, damping: act.damping,
                        swell: act.swell, shareBefore: director.before.share, style: act.style, isNew: isNew ? 1 : 0)
    }

    /// За частицами в том же буфере лежат их места в прошлом кадре.
    private var placesOffset: Int { count * 2 * MemoryLayout<SIMD4<Float>>.stride }

    private func moveMotes(_ uniforms: inout Uniforms, in buffer: any MTLCommandBuffer) {
        guard let encoder = buffer.makeComputeCommandEncoder() else { return }
        let figures = [director.act.main, director.act.side, director.before.main, director.before.side]
        let bands = Array(ear.history.prefix(WavesState.bandCount))
        encoder.setComputePipelineState(fly)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setBytes(figures, length: figures.count * MemoryLayout<SwarmFigure>.stride, index: 1)
        encoder.setBytes(bands, length: bands.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setBuffer(motes, offset: 0, index: 3)
        encoder.setBuffer(motes, offset: placesOffset, index: 4)
        encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: min(256, fly.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
        encoder.endEncoding()
    }

    private func paint(_ uniforms: inout Uniforms, on scene: any MTLTexture, over last: any MTLTexture, in buffer: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor(), length = MemoryLayout<Uniforms>.stride
        pass.colorAttachments[0].texture = scene
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(fade)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.setFragmentTexture(last, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(dots)
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setVertexBuffer(motes, offset: 0, index: 1)
        if style == .pulse {
            encoder.setVertexBuffer(motes, offset: placesOffset, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        } else {
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
        encoder.endEncoding()
    }

    private func prepareScene(_ size: SIMD2<Float>) {
        let width = Int(size.x), height = Int(size.y)
        guard scene?.width != width || scene?.height != height else { return }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.sceneFormat, width: width, height: height, mipmapped: true)
        info.usage = [.renderTarget, .shaderRead]
        info.storageMode = .private
        (scene, last, hasTrail) = (device.makeTexture(descriptor: info), device.makeTexture(descriptor: info), false)
    }
}
