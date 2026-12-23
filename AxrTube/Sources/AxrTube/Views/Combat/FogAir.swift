import Metal

/// Сетка воздуха и дыма. Каждый кадр луч толкает воздух, а воздух уносит дым.
@MainActor
final class FogAir {
    /// Воздуху хватает грубой сетки, дым вдвое подробнее.
    private static let rows = 80, widest = 320, pressureRounds = 16

    /// Порядок и размеры полей те же, что у `Air` в `FogAirShader`.
    private struct Uniforms {
        var cells: SIMD2<Float>
        var step: Float, aspect: Float, level: Float, hit: Float, surge: Float, presence: Float, time: Float
    }

    /// Две копии: из одной читают, в другую пишут, затем меняются местами.
    private struct Pair {
        var now: any MTLTexture, next: any MTLTexture
        mutating func swap() { (now, next) = (next, now) }
    }

    private let device: any MTLDevice
    private let push, press, settle, carry: any MTLComputePipelineState
    private var air, pressure, smoke: Pair?

    var smokeTexture: (any MTLTexture)? { smoke?.now }
    var airTexture: (any MTLTexture)? { air?.now }

    init(library: any MTLLibrary, device: any MTLDevice) async throws {
        self.device = device
        func pipeline(_ name: String) async throws -> any MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else { throw CocoaError(.featureUnsupported) }
            return try await device.makeComputePipelineState(function: function)
        }
        push = try await pipeline("fogPush")
        press = try await pipeline("fogPress")
        settle = try await pipeline("fogSettle")
        carry = try await pipeline("fogCarry")
    }

    func advance(_ state: FogState, aspect: Float, in buffer: any MTLCommandBuffer) {
        prepare(columns: min(Self.widest, max(Self.rows, Int((Float(Self.rows) * aspect).rounded()))))
        guard state.step > 0, var air, var pressure, var smoke, let encoder = buffer.makeComputeCommandEncoder() else { return }
        var uniforms = Uniforms(cells: SIMD2(Float(air.now.width), Float(air.now.height)), step: Float(state.step), aspect: aspect,
                                level: state.level, hit: state.hit, surge: state.surge, presence: state.presence,
                                time: Float(state.time.truncatingRemainder(dividingBy: 3600)))
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setBytes(state.waves, length: FogState.waveCount * MemoryLayout<Float>.stride, index: 1)
        encoder.setBytes(state.pushes, length: state.pushes.count * MemoryLayout<Float>.stride, index: 2)
        run(push, &air, with: nil, encoder)
        for _ in 0..<Self.pressureRounds { run(press, &pressure, with: air.now, encoder) }
        run(settle, &air, with: pressure.now, encoder)
        run(carry, &smoke, with: air.now, encoder)
        encoder.endEncoding()
        (self.air, self.pressure, self.smoke) = (air, pressure, smoke)
    }

    private func run(_ pipeline: any MTLComputePipelineState, _ pair: inout Pair, with other: (any MTLTexture)?,
                     _ encoder: any MTLComputeCommandEncoder) {
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(pair.now, index: 0)
        encoder.setTexture(pair.next, index: 1)
        encoder.setTexture(other, index: 2)
        let wide = pipeline.threadExecutionWidth
        encoder.dispatchThreads(MTLSize(width: pair.next.width, height: pair.next.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: wide, height: pipeline.maxTotalThreadsPerThreadgroup / wide, depth: 1))
        pair.swap()
    }

    /// Новая сетка нужна в начале и когда экран сменил пропорции.
    private func prepare(columns: Int) {
        guard air?.now.width != columns else { return }
        air = pair(.rg16Float, columns, Self.rows, pixelBytes: 4)
        pressure = pair(.r16Float, columns, Self.rows, pixelBytes: 2)
        smoke = pair(.rg16Float, columns * 2, Self.rows * 2, pixelBytes: 4)
    }

    private func pair(_ format: MTLPixelFormat, _ width: Int, _ height: Int, pixelBytes: Int) -> Pair? {
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        info.usage = [.shaderRead, .shaderWrite]
        info.storageMode = .shared
        // В новой памяти мусор: без очистки дым начался бы со случайных пятен.
        let empty = [UInt8](repeating: 0, count: width * height * pixelBytes)
        func texture() -> (any MTLTexture)? {
            let texture = device.makeTexture(descriptor: info)
            texture?.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: empty, bytesPerRow: width * pixelBytes)
            return texture
        }
        guard let now = texture(), let next = texture() else { return nil }
        return Pair(now: now, next: next)
    }
}
