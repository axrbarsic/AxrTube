import CoreGraphics
import CoreText
import Foundation
import Metal

/// Лист из 64 знаков: зеркальная катакана и цифры, как в «Матрице».
enum RoomGlyphs {
    static let perSide = 8, cell = 64
    static let signs = Array("ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789AXR:=*+-<>")

    static func sheet(on device: any MTLDevice, queue: any MTLCommandQueue) -> (any MTLTexture)? {
        let side = perSide * cell
        guard let page = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let font = CTFontCreateWithName("HiraginoSans-W6" as CFString, CGFloat(cell) * 0.82, nil)
        for index in 0..<perSide * perSide {
            let sign = signs[index % signs.count]
            let text = NSAttributedString(string: String(sign), attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
            ])
            let line = CTLineCreateWithAttributedString(text), box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let middle = CGPoint(x: (Double(index % perSide) + 0.5) * Double(cell), y: Double(side) - (Double(index / perSide) + 0.5) * Double(cell))
            page.saveGState()
            page.translateBy(x: middle.x, y: middle.y)
            page.scaleBy(x: sign.isASCII ? 1 : -1, y: 1)
            page.textPosition = CGPoint(x: -box.midX, y: -box.midY)
            CTLineDraw(line, page)
            page.restoreGState()
        }
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: side, height: side, mipmapped: true)
        guard let data = page.data, let texture = device.makeTexture(descriptor: info), let buffer = queue.makeCommandBuffer(),
              let shrink = buffer.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: data, bytesPerRow: side)
        // Издали знаки мелкие: без уменьшенных копий они бы мерцали.
        shrink.generateMipmaps(for: texture)
        shrink.endEncoding()
        buffer.commit()
        return texture
    }
}
