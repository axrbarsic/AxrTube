import Metal
import simd

/// Рисует «Монолит»: места слов считает процессор, видеочип только раскрашивает.
@MainActor
final class WallRenderer {
    /// Порядок и размеры полей те же, что у `Wall` в `WallShader`.
    private struct Uniforms {
        var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var light = SIMD4<Float>()
        var size = SIMD2<Float>()
        var time: Float = 0, level: Float = 0, hit: Float = 0, glow: Float = 0
    }

    private struct Cell { var place = SIMD4<Float>(), ink = SIMD4<Float>(), look = SIMD4<Float>() }

    /// Набранный экран текста.
    private struct Sheet { let texture: any MTLTexture, places: [SIMD4<Float>] }

    /// Кадров в работе у экрана не больше трёх: четвёртый набор мест всегда свободен.
    private static let queued = 4
    /// Дальше этого буквы не вытягиваются, даже если слов на экран не хватило.
    private static let tallest: CGFloat = 1.45

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let lighting: any MTLRenderPipelineState
    private let plating: any MTLRenderPipelineState
    private let lettering: any MTLRenderPipelineState
    private var cells: [any MTLBuffer] = []
    private var frame = 0
    private var sheets: [Int: Sheet] = [:]
    private var light = SIMD4<Float>()

    init(device: any MTLDevice) async throws {
        self.device = device
        let library = try await device.makeLibrary(source: WallShader.source, options: nil)
        guard let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        self.queue = queue
        func pipeline(_ vertex: String, _ fragment: String, blends: Bool) async throws -> any MTLRenderPipelineState {
            let setup = MTLRenderPipelineDescriptor()
            setup.vertexFunction = library.makeFunction(name: vertex)
            setup.fragmentFunction = library.makeFunction(name: fragment)
            guard let target = setup.colorAttachments[0] else { throw CocoaError(.featureUnsupported) }
            target.pixelFormat = FogRenderer.pixelFormat
            target.isBlendingEnabled = blends
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try await device.makeRenderPipelineState(descriptor: setup)
        }
        lighting = try await pipeline("wallBack", "wallLight", blends: false)
        plating = try await pipeline("wallPlate", "wallGlow", blends: true)
        lettering = try await pipeline("wallLetter", "wallInk", blends: true)
    }

    func has(_ page: Int) -> Bool { sheets[page] != nil }

    func show(_ ink: WallInk, as page: Int) {
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: ink.width, height: ink.height, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: info) else { return }
        ink.pixels.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            texture.replace(region: MTLRegionMake2D(0, 0, ink.width, ink.height), mipmapLevel: 0, withBytes: start, bytesPerRow: ink.width)
        }
        sheets[page] = Sheet(texture: texture, places: ink.places)
    }

    /// Оставляет в памяти только нужные экраны.
    func keep(_ pages: Set<Int>) {
        if sheets.keys.contains(where: { !pages.contains($0) }) { sheets = sheets.filter { pages.contains($0.key) } }
    }

    func draw(_ wall: WallState, plan: WallPlan, voice fog: FogState, palette: FogPalette, into pass: MTLRenderPassDescriptor,
              finish: (any MTLCommandBuffer) -> Void) {
        let pages = [wall.leaving, wall.page].compactMap { $0 }.filter { plan.pages.indices.contains($0) && has($0) }
        let shown = pages.map { (page: $0, cells: wall.cells($0, of: plan)) }
        guard let room = room(for: shown.reduce(0) { $0 + $1.cells.count }), let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var s = uniforms(wall, fog, palette, plan.area.size, shown.flatMap(\.cells))
        encoder.setVertexBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&s, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setRenderPipelineState(lighting)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        var first = 0
        for item in shown {
            guard let sheet = sheets[item.page], sheet.places.count == item.cells.count, !item.cells.isEmpty else { continue }
            let list = room.contents().bindMemory(to: Cell.self, capacity: first + item.cells.count)
            for (index, cell) in item.cells.enumerated() {
                let page = plan.pages[item.page], number = page.words.lowerBound + index
                list[first + index] = Self.cell(cell, ink: sheet.places[index], natural: plan.words[number].width)
            }
            encoder.setVertexBuffer(room, offset: first * MemoryLayout<Cell>.stride, index: 1)
            encoder.setFragmentTexture(sheet.texture, index: 0)
            for state in [plating, lettering] {
                encoder.setRenderPipelineState(state)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: item.cells.count)
            }
            first += item.cells.count
        }
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }

    private static func cell(_ cell: WallState.Cell, ink: SIMD4<Float>, natural: CGFloat) -> Cell {
        let place = cell.place, tall = min(place.height, place.width / natural * tallest)
        return Cell(place: SIMD4(Float(place.minX), Float(place.minY), Float(place.width), Float(place.height)), ink: ink,
                    look: SIMD4(cell.spoken, cell.said, cell.wave, Float(tall)))
    }

    private func room(for count: Int) -> (any MTLBuffer)? {
        let length = max(count, 1) * MemoryLayout<Cell>.stride
        if cells.first.map({ $0.length < length }) ?? true {
            cells = (0..<Self.queued).compactMap { _ in device.makeBuffer(length: length * 2, options: .storageModeShared) }
        }
        guard cells.count == Self.queued else { return nil }
        frame = (frame + 1) % Self.queued
        return cells[frame]
    }

    private func uniforms(_ wall: WallState, _ fog: FogState, _ palette: FogPalette, _ size: CGSize, _ cells: [WallState.Cell]) -> Uniforms {
        let c = palette.colors
        var s = Uniforms(colors: (c[0], c[1], c[2], c[3], c[4]))
        s.size = SIMD2(Float(size.width), Float(size.height))
        s.time = Float(wall.time.truncatingRemainder(dividingBy: 3600))
        (s.level, s.hit) = (fog.level, fog.hit)
        // Свет стоит между гаснущим и загорающимся словом, поэтому переходит, а не прыгает.
        var spot = SIMD2<Float>(), weight: Float = 0
        for cell in cells where cell.spoken > 0 {
            spot += SIMD2(Float(cell.place.midX), Float(cell.place.midY)) * cell.spoken
            weight += cell.spoken
        }
        if weight > 0.001 { light = SIMD4(spot.x / weight, spot.y / weight, 0, 0) }
        light.z = min(s.size.x, s.size.y) * (0.34 + 0.16 * fog.level)
        s.light = light
        s.glow = min(weight, 1) * (0.35 + 0.65 * fog.presence)
        return s
    }
}
