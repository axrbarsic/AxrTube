import Metal

/// Пять оттенков тумана: от фона до самого яркого места.
struct FogPalette: Equatable {
    let colors: [SIMD4<Float>]

    init(_ hex: [UInt32]) {
        colors = hex.map { SIMD4(Float($0 >> 16 & 0xFF), Float($0 >> 8 & 0xFF), Float($0 & 0xFF), 255) / 255 }
    }

    /// Цвет, которым заливают окно до рисования.
    var backdrop: MTLClearColor {
        MTLClearColor(red: Double(colors[0].x), green: Double(colors[0].y), blue: Double(colors[0].z), alpha: 1)
    }

    static let matrix = FogPalette([0x030B07, 0x06402A, 0x12A05A, 0x4FFF94, 0xE4FFEF])
    static let dark = FogPalette([0x14181D, 0x163A5F, 0x2272B8, 0x3EA6FF, 0xE6F4FF])
    static let light = FogPalette([0xF2F4F7, 0xC4DBF5, 0x74ABEA, 0x1F74DB, 0x04306E])
}

/// Живая картинка осциллографа: каждый кадр получает услышанное и рисует его по-своему.
@MainActor
protocol ScopeRenderer: AnyObject {
    init(device: any MTLDevice) async throws
    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void)
}

/// Двигает и рисует туман видеочипом: процессор только передаёт громкость и форму луча.
@MainActor
final class FogRenderer: ScopeRenderer {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// Порядок и размеры полей те же, что у `Fog` в `FogShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var size: SIMD2<Float>
        var time: Float, level: Float, hit: Float, presence: Float, sparks: Float
    }

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private let air: FogAir

    init(device: any MTLDevice) async throws {
        self.device = device
        let library = try await device.makeLibrary(source: FogShader.source, options: nil)
        let setup = MTLRenderPipelineDescriptor()
        setup.vertexFunction = library.makeFunction(name: "fogCorner")
        setup.fragmentFunction = library.makeFunction(name: "fogColor")
        setup.colorAttachments[0].pixelFormat = Self.pixelFormat
        pipeline = try await device.makeRenderPipelineState(descriptor: setup)
        air = try await FogAir(library: library, device: device)
        guard let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        self.queue = queue
    }

    func draw(_ state: FogState, palette: FogPalette, sparks: Bool, size: SIMD2<Float>, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        guard size.x > 0, size.y > 0, let buffer = queue.makeCommandBuffer() else { return }
        air.advance(state, aspect: size.x / size.y, in: buffer)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let c = palette.colors
        // Время по кругу: у больших чисел `Float` теряет дробную часть, и движение стало бы рваным.
        var uniforms = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]), size: size,
                                time: Float(state.time.truncatingRemainder(dividingBy: 3600)), level: state.level,
                                hit: state.hit, presence: state.presence, sparks: sparks ? 1 : 0)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(state.waves, length: state.waves.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setFragmentTexture(air.smokeTexture, index: 0)
        encoder.setFragmentTexture(air.airTexture, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }
}
