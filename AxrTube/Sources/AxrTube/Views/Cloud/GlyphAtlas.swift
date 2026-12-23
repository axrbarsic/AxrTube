import CoreGraphics
import CoreText
import Metal

/// Все печатные символы ASCII одной картинкой: 16 в ряд, шесть рядов, с уменьшенными копиями для дали.
enum GlyphAtlas {
    static let columns = 16, rows = 6, count = 94
    private static let cell = 64

    static func make(device: any MTLDevice, queue: any MTLCommandQueue) -> (any MTLTexture)? {
        let width = cell * columns, height = cell * rows
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        canvas.setFillColor(gray: 1, alpha: 1)
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(cell) * 0.72, nil)
        let keys = [NSAttributedString.Key(kCTFontAttributeName as String): font as Any,
                    NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
        for index in 0..<count {
            guard let code = Unicode.Scalar(33 + index) else { continue }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(Character(code)), attributes: keys))
            let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let x = CGFloat(index % columns) + 0.5, y = CGFloat(rows - 1 - index / columns) + 0.5
            canvas.textPosition = CGPoint(x: x * CGFloat(cell) - box.midX, y: y * CGFloat(cell) - box.midY)
            CTLineDraw(line, canvas)
        }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: true)
        guard let pixels = canvas.data, let texture = device.makeTexture(descriptor: info),
              let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width)
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        buffer.commit()
        return texture
    }
}
