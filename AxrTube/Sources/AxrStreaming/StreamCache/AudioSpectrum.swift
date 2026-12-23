import Accelerate
import Foundation

/// Раскладывает последние мгновения звука на полосы от басов к шипящим, как эквалайзер.
/// Готовит всё заранее, поэтому разбор одного мгновения почти ничего не стоит.
public final class AudioSpectrum {
    public static let bandCount = 24
    /// Столько отсчётов нужно на одно мгновение: около 0,02 с.
    public static let window = 1024
    private static let lowest = 70.0, highest = 9000.0

    private let transform: vDSP.FFT<DSPSplitComplex>
    private let shape = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: window, isHalfWindow: false)
    /// Какие точки разложения попадают в каждую полосу.
    private let ranges: [Range<Int>]
    private var shaped = [Float](repeating: 0, count: window)
    private var real = [Float](repeating: 0, count: window / 2)
    private var imaginary = [Float](repeating: 0, count: window / 2)
    private var power = [Float](repeating: 0, count: window / 2)

    public init?(sampleRate: Double) {
        guard sampleRate > 0, let transform = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self) else { return nil }
        self.transform = transform
        let half = Self.window / 2, width = sampleRate / Double(Self.window)
        let top = min(Self.highest, sampleRate * 0.45)
        func point(_ band: Int) -> Int {
            Int((Self.lowest * pow(top / Self.lowest, Double(band) / Double(Self.bandCount)) / width).rounded())
        }
        ranges = (0..<Self.bandCount).map { band in
            let low = min(max(point(band), 1), half - 1)
            return low..<min(max(point(band + 1), low + 1), half)
        }
    }

    /// Громкость каждой полосы, 0…1. Короткий кусок дополняется тишиной.
    public func bands(of samples: some Collection<Float>) -> [Float] {
        var index = 0
        for sample in samples.suffix(Self.window) {
            shaped[index] = sample.isFinite ? sample * shape[index] : 0
            index += 1
        }
        while index < Self.window { shaped[index] = 0; index += 1 }
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                guard let r = real.baseAddress, let i = imaginary.baseAddress else { return }
                var split = DSPSplitComplex(realp: r, imagp: i)
                shaped.withUnsafeBytes {
                    vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(Self.window / 2))
                }
                transform.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }
        return ranges.enumerated().map { band, range in
            let loudest = power[range].max() ?? 0
            // Полный размах синуса даёт здесь 0 дБ. Высокие в голосе тише басов, поэтому их слегка поднимаем.
            let level = 10 * log10(loudest / Float(Self.window * Self.window / 4) + 1e-12) + Float(band) * 0.9
            return min(max((level + 72) / 66, 0), 1)
        }
    }
}
