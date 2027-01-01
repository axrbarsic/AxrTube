import CoreML
import CoreVideo
import Foundation
import VideoToolbox

/// Кадр камеры. Буфер после съёмки никто не меняет, поэтому его можно отдать другой очереди.
struct RoomFrame: @unchecked Sendable {
    let picture: CVPixelBuffer
    let number: Int
}

/// Глубина по одному кадру: Depth Anything 3 Small (Apache-2.0), всё на самом телефоне.
actor RoomDepth {
    static let side = 504
    private let model: MLModel
    private let input: CVPixelBuffer
    private let scaler: VTPixelTransferSession
    private var range: (low: Float, high: Float)?
    private var last: [Float] = []

    /// `package` — папка `.mlpackage`. Собранная под телефон модель остаётся рядом: второй раз она открывается быстро.
    init(package: URL) async throws {
        let built = package.deletingPathExtension().appendingPathExtension("mlmodelc")
        if !FileManager.default.fileExists(atPath: built.path) {
            let fresh = try await MLModel.compileModel(at: package)
            try? FileManager.default.removeItem(at: built)
            try FileManager.default.moveItem(at: fresh, to: built)
        }
        let setup = MLModelConfiguration()
        // Видеочип занят картинкой.
        setup.computeUnits = .cpuAndNeuralEngine
        model = try await MLModel.load(contentsOf: built, configuration: setup)
        var buffer: CVPixelBuffer?, session: VTPixelTransferSession?
        CVPixelBufferCreate(nil, Self.side, Self.side, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        guard let buffer, let session else { throw CocoaError(.featureUnsupported) }
        (input, scaler) = (buffer, session)
    }

    /// Насколько близко каждая точка: 0 — дальше всего, 1 — ближе всего.
    func look(_ frame: RoomFrame) throws -> [Float16] {
        guard VTPixelTransferSessionTransferImage(scaler, from: frame.picture, to: input) == noErr else { throw CocoaError(.featureUnsupported) }
        let asked = try MLDictionaryFeatureProvider(dictionary: ["image": input])
        guard let answer = try model.prediction(from: asked).featureValue(for: "depth")?.multiArrayValue else {
            throw CocoaError(.coderInvalidValue)
        }
        let side = Self.side
        var far = [Float](repeating: 0, count: side * side)
        answer.withUnsafeBytes { bytes in
            let raw = bytes.bindMemory(to: Float16.self)
            let stride = answer.strides[1].intValue
            for y in 0..<side { for x in 0..<side { far[y * side + x] = Float(raw[y * stride + x]) } }
        }
        last = Self.near(far, range: &range, before: last)
        return last.map { Float16($0) }
    }

    /// Модель говорит, насколько точка далека, в своих единицах. Края шкалы плавают, поэтому берём их без выбросов и плавно.
    static func near(_ far: [Float], range: inout (low: Float, high: Float)?, before: [Float]) -> [Float] {
        let few = stride(from: 0, to: far.count, by: 61).map { far[$0] }.filter(\.isFinite).sorted()
        guard few.count > 50 else { return before.isEmpty ? [Float](repeating: 0, count: far.count) : before }
        let now = (low: max(few[few.count / 50], 0.001), high: max(few[few.count * 49 / 50], 0.002))
        let old = range ?? now
        let edge = (low: old.low + (now.low - old.low) * 0.25, high: old.high + (now.high - old.high) * 0.25)
        range = edge
        // Стена во весь кадр — ровная: не растягиваем шум на всю глубину.
        let top = log(edge.high), span = max(top - log(edge.low), 0.25)
        let hasOld = before.count == far.count
        return far.indices.map { index in
            let near = min(max((top - log(max(far[index], 0.001))) / span, 0), 1)
            guard hasOld else { return near }
            // Мелкая дрожь гасится, настоящее движение проходит сразу.
            let shift = near - before[index]
            return before[index] + shift * min(0.35 + abs(shift) * 4, 1)
        }
    }
}
