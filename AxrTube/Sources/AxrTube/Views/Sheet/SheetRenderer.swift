import Metal
import simd

/// Качает и рисует полотно. Узлы пружин живут в памяти видеочипа, процессор передаёт только голос и палец.
@MainActor
final class SheetRenderer {
    nonisolated static let overscan = 28
    /// Самый крупный шаг пружин: от большего жёсткая резина раскачалась бы.
    private static let longestStep = 1.0 / 230
    private static let smokeFormat = MTLPixelFormat.rg16Float

    /// Порядок и размеры полей те же, что у `Sheet` в `SheetShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var plate = SIMD4<Float>()
        var size = SIMD2<Float>(), page = SIMD2<Float>(), grabHome = SIMD2<Float>(), grabNow = SIMD2<Float>(), grabSpeed = SIMD2<Float>()
        var time: Float = 0, dt: Float = 0, scroll: Float = 0, drag: Float = 0, level: Float = 0, hit: Float = 0
        var glow: Float = 0, knock: Float = 0, grab: Float = 0, flow: Float = 0, plume: Float = 1
    }

    struct Node { var shift = SIMD4<Float>(), speed = SIMD4<Float>() }

    let device: any MTLDevice
    private let style: SheetStyle
    private let queue: any MTLCommandQueue
    private let pulling: any MTLComputePipelineState
    private let smoking: any MTLRenderPipelineState
    private let painting: any MTLRenderPipelineState
    private var nodes: [any MTLBuffer]
    private var air: [any MTLTexture] = []
    private var ink: (any MTLTexture)?
    private var inkSize = SIMD2<Float>(1, 1)

    init(device: any MTLDevice, style: SheetStyle = .strip) async throws {
        (self.device, self.style) = (device, style)
        let library = try await device.makeLibrary(source: SheetShader.source(style), options: nil)
        guard let pull = library.makeFunction(name: "sheetPull"), let queue = device.makeCommandQueue() else {
            throw CocoaError(.featureUnsupported)
        }
        pulling = try await device.makeComputePipelineState(function: pull)
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            setup.colorAttachments[0].pixelFormat = format
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        smoking = try await pipeline("sheetCorner", "sheetSmoke", Self.smokeFormat)
        painting = try await pipeline("sheetPoint", "sheetColor", FogRenderer.pixelFormat)
        let still = [Node](repeating: Node(), count: style.columns * style.rows)
        nodes = (0..<2).compactMap { _ in
            device.makeBuffer(bytes: still, length: still.count * MemoryLayout<Node>.stride, options: .storageModeShared)
        }
        guard nodes.count == 2 else { throw CocoaError(.featureUnsupported) }
        self.queue = queue
    }

    /// Насколько сдвинут каждый узел: для проверок.
    var shifts: [SIMD3<Float>] {
        let list = nodes[0].contents().bindMemory(to: Node.self, capacity: style.columns * style.rows)
        return (0..<style.columns * style.rows).map { let u = list[$0].shift; return SIMD3(u.x, u.y, u.z) }
    }

    func show(_ page: SheetPage) {
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: page.channels == 2 ? .rg8Unorm : .r8Unorm, width: page.pixelWidth,
                                                            height: page.pixelHeight, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: info) else { return }
        page.pixels.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            texture.replace(region: MTLRegionMake2D(0, 0, page.pixelWidth, page.pixelHeight), mipmapLevel: 0,
                            withBytes: start, bytesPerRow: page.pixelWidth * page.channels)
        }
        (ink, inkSize) = (texture, SIMD2(Float(page.size.width), Float(page.size.height)))
    }

    func draw(_ sheet: SheetState, voice fog: FogState, palette: FogPalette, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        guard size.x > 0, size.y > 0, let ink, let buffer = queue.makeCommandBuffer() else { return }
        prepareAir(size)
        guard air.count == 2 else { return }
        var s = uniforms(sheet, fog, palette, size)
        pull(&s, passes: Self.passes(sheet.step), voice: sheet.voice, in: buffer)
        blow(&s, ink: ink, in: buffer)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(painting)
        encoder.setVertexBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setVertexBuffer(nodes[0], offset: 0, index: 1)
        encoder.setFragmentBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(ink, index: 0)
        encoder.setFragmentTexture(air[0], index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: (style.columns - 1) * (style.rows - 1) * 6)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }

    private func uniforms(_ sheet: SheetState, _ fog: FogState, _ palette: FogPalette, _ size: SIMD2<Float>) -> Uniforms {
        let c = palette.colors
        var s = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]))
        let plate = sheet.plate
        s.plate = SIMD4(Float(plate.minX), Float(plate.minY) - sheet.scroll, Float(plate.width), Float(plate.height))
        (s.size, s.page) = (size, inkSize)
        if let pull = sheet.pull { (s.grabHome, s.grabNow, s.grabSpeed, s.grab) = (pull.from, pull.to, pull.speed, 1) }
        s.time = Float(sheet.time.truncatingRemainder(dividingBy: 3600))
        let passes = Self.passes(sheet.step)
        s.dt = Float(sheet.step) / Float(passes)
        (s.scroll, s.drag, s.level, s.hit) = (sheet.scroll, sheet.drag, fog.level, fog.hit)
        (s.glow, s.knock) = (sheet.glow, sheet.knock / Float(passes))
        s.plume = style.plume
        // На паузе дым застывает вместе с текстом, а не тает впустую.
        s.flow = Float(sheet.step) * max(fog.presence, s.grab)
        return s
    }

    private static func passes(_ step: Double) -> Int { max(1, Int((step / longestStep).rounded(.up))) }

    private func pull(_ s: inout Uniforms, passes: Int, voice: [Float], in buffer: any MTLCommandBuffer) {
        guard s.dt > 0 else { return }
        for _ in 0..<passes {
            guard let encoder = buffer.makeComputeCommandEncoder() else { return }
            encoder.setComputePipelineState(pulling)
            encoder.setBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setBytes(voice, length: voice.count * MemoryLayout<Float>.stride, index: 1)
            encoder.setBuffer(nodes[0], offset: 0, index: 2)
            encoder.setBuffer(nodes[1], offset: 0, index: 3)
            encoder.dispatchThreads(MTLSize(width: style.columns, height: style.rows, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: 9, height: 7, depth: 1))
            encoder.endEncoding()
            nodes.swapAt(0, 1)
        }
    }

    private func blow(_ s: inout Uniforms, ink: any MTLTexture, in buffer: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = air[1]
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard s.flow > 0, let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(smoking)
        encoder.setFragmentBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(air[0], index: 0)
        encoder.setFragmentTexture(ink, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        air.swapAt(0, 1)
    }

    /// Дым размыт по природе: удвоенная чёткость экрана ему не нужна.
    private func prepareAir(_ size: SIMD2<Float>) {
        let width = max(Int(size.x * style.air), 1), height = max(Int(size.y * style.air), 1)
        guard air.first?.width != width || air.first?.height != height else { return }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.smokeFormat, width: width, height: height, mipmapped: false)
        info.usage = [.renderTarget, .shaderRead]
        info.storageMode = .shared
        let empty = [UInt16](repeating: 0, count: width * height * 2)
        air = (0..<2).compactMap { _ in
            let texture = device.makeTexture(descriptor: info)
            texture?.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: empty, bytesPerRow: width * 4)
            return texture
        }
    }
}
