import CoreVideo
import Metal
import simd

/// Рисует комнату знаками. Места знаков считает сам видеочип, процессор передаёт только кадр, глубину и звук.
@MainActor
final class RoomRenderer {
    /// Порядок и размеры полей те же, что у `Room` в `RoomShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var size = SIMD2<Float>(), turn = SIMD2<Float>()
        var cameraAspect: Float = 1, time: Float = 0, level: Float = 0, hit: Float = 0, sweep: Float = 0
        var ready: Float = 0, fresh: Float = 0
        var columns: UInt32 = 0, rows: UInt32 = 0
    }

    /// Ширина знака в точках экрана и сколько их бывает самое большее.
    private static let width: Float = 5.4, most: Float = 190

    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private let glyphs: any MTLTexture
    private let cache: CVMetalTextureCache
    private var depths: [any MTLTexture]
    private var newest = 0
    private var picture: CVMetalTexture?
    private var cameraAspect: Float = 1
    /// Когда пришла последняя глубина и как часто они приходят: между ними рельеф переходит плавно.
    private var came = 0.0, pace = 0.06

    var hasPicture: Bool { picture != nil }

    init(device: any MTLDevice) async throws {
        let library = try await device.makeLibrary(source: RoomShader.source, options: nil)
        let setup = MTLRenderPipelineDescriptor()
        setup.vertexFunction = library.makeFunction(name: "roomGlyph")
        setup.fragmentFunction = library.makeFunction(name: "roomInk")
        guard let target = setup.colorAttachments[0] else { throw CocoaError(.featureUnsupported) }
        target.pixelFormat = FogRenderer.pixelFormat
        // Знаки светятся: где их больше, там ярче, и порядок рисования не важен.
        target.isBlendingEnabled = true
        target.destinationRGBBlendFactor = .one
        target.destinationAlphaBlendFactor = .one
        pipeline = try await device.makeRenderPipelineState(descriptor: setup)
        let side = RoomDepth.side
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: side, height: side, mipmapped: false)
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        depths = (0..<4).compactMap { _ in device.makeTexture(descriptor: info) }
        guard let queue = device.makeCommandQueue(), let glyphs = RoomGlyphs.sheet(on: device, queue: queue), let cache, depths.count == 4
        else { throw CocoaError(.featureUnsupported) }
        (self.queue, self.glyphs, self.cache) = (queue, glyphs, cache)
    }

    func see(_ frame: CVPixelBuffer) {
        let width = CVPixelBufferGetWidth(frame), height = CVPixelBufferGetHeight(frame)
        var texture: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, frame, nil, .bgra8Unorm, width, height, 0, &texture)
        guard let texture else { return }
        (picture, cameraAspect) = (texture, Float(width) / Float(height))
    }

    func feel(_ near: [Float16], at now: Double) {
        guard near.count == RoomDepth.side * RoomDepth.side else { return }
        newest = (newest + 1) % depths.count
        let side = RoomDepth.side
        near.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            depths[newest].replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: start, bytesPerRow: side * 2)
        }
        if came > 0 { pace += (min(max(now - came, 0.02), 0.3) - pace) * 0.3 }
        came = now
    }

    /// - Parameter scale: сколько пикселей в точке экрана.
    func draw(_ room: RoomState, voice fog: FogState, palette: FogPalette, size: SIMD2<Float>, scale: Float, at now: Double,
              into pass: MTLRenderPassDescriptor, finish: (any MTLCommandBuffer) -> Void) {
        guard size.x > 0, size.y > 0, let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        if let picture, let camera = CVMetalTextureGetTexture(picture) {
            let c = palette.colors
            var s = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]))
            (s.size, s.turn, s.cameraAspect) = (size, room.turn, cameraAspect)
            s.time = Float(room.time.truncatingRemainder(dividingBy: 3600))
            (s.level, s.hit, s.sweep, s.ready) = (max(fog.level, room.rest * (1 - fog.presence)), fog.hit, room.sweep, room.ready)
            s.fresh = Float(min(max((now - came) / pace, 0), 1))
            let columns = min(max(size.x / scale / Self.width, 24), Self.most)
            s.columns = UInt32(columns)
            s.rows = UInt32(columns * size.y / size.x * 0.84)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setVertexTexture(camera, index: 0)
            encoder.setVertexTexture(depths[(newest + depths.count - 1) % depths.count], index: 1)
            encoder.setVertexTexture(depths[newest], index: 2)
            encoder.setFragmentTexture(glyphs, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(s.columns * s.rows))
            // Кадр камеры нельзя отпустить раньше, чем его дорисуют.
            let held = Held(picture)
            buffer.addCompletedHandler { _ in held.release() }
        }
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }
}

private final class Held: @unchecked Sendable {
    private var texture: CVMetalTexture?
    init(_ texture: CVMetalTexture) { self.texture = texture }
    func release() { texture = nil }
}
