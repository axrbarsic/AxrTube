import AppKit

// Мерит снимки: где на самом деле краска каждой надписи, какая под ней плашка и какой рисунок у значка.
// Надпись, которой на картинке не видно (её закрыл другой экран), отбрасывает.
//   read_shots <папка> …      рядом с каждым снимком появляется <имя>.seen.json

struct Line: Codable { let text: String, size: Double, weight: Int, x, y, w, h: Double, color: [Int], back: [Int], box: Box? }
struct Box: Codable { let x, y, w, h: Double }
struct Sign: Codable { let label: String, x, y, w, h: Double, color: [Int], shape: [Double] }
struct Seen: Codable { let lines: [Line], signs: [Sign] }
struct Shot: Codable { let width: Double, items: [Item], texts: [Words] }
struct Words: Codable { let text: String, size: Double, weight: Int, ink: [Int], alpha, x, y, w, h: Double }
struct Item: Codable { let label: String, isButton: Bool, x, y, w, h: Double }

/// Точки снимка.
struct Pixels {
    let width, height: Int, bytes: [UInt8]

    init(_ image: CGImage) {
        (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bytes = bytes
    }

    func color(_ x: Int, _ y: Int) -> [Int] { let at = (y * width + x) * 4; return [Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2])] }

    static func far(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { abs($0 - $1) }.max()! }

    /// Фон — самый частый цвет, краска — самый частый из далёких от него; место — где эта краска есть.
    func ink(_ area: CGRect) -> (place: CGRect, color: [Int], back: [Int])? {
        let area = area.intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
        guard area.width > 2, area.height > 2 else { return nil }
        var counts: [[Int]: Int] = [:]
        let xs = Int(area.minX)..<min(Int(area.maxX), width), ys = Int(area.minY)..<min(Int(area.maxY), height)
        for y in ys { for x in xs { counts[color(x, y).map { $0 / 8 * 8 }, default: 0] += 1 } }
        guard let back = counts.max(by: { $0.value < $1.value })?.key else { return nil }
        guard let widest = counts.keys.map({ Self.far($0, back) }).max(), widest > 40 else { return nil }
        let paint = counts.filter { Self.far($0.key, back) > widest * 7 / 10 }.max { $0.value < $1.value }!.key
        var (left, right, top, bottom) = (Int.max, -1, Int.max, -1)
        for y in ys { for x in xs where Self.far(color(x, y), back) > widest / 2 {
            (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
        } }
        guard right >= 0 else { return nil }
        return (CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1), paint, back)
    }

    func isEven(_ area: CGRect, back: [Int]) -> Bool {
        let area = area.intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
        guard !area.isEmpty else { return true }
        var odd = 0
        for y in Int(area.minY)..<Int(area.maxY) { for x in Int(area.minX)..<Int(area.maxX) where Self.far(color(x, y), back) > 40 { odd += 1 } }
        return Double(odd) < Double(area.width * area.height) * 0.1
    }

    /// Плашка под текстом: докуда от него во все стороны тянется тот же фон. Во всю ширину — значит, плашки нет.
    func box(_ ink: CGRect, back: [Int]) -> CGRect? {
        func walk(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int) -> Int? {
            var (x, y) = (x, y)
            while x >= 0, y >= 0, x < width, y < height {
                if Self.far(color(x, y), back) > 9 { return dx == 0 ? y : x }
                (x, y) = (x + dx, y + dy)
            }
            return nil
        }
        let row = Int(ink.minY) - 4, column = Int(ink.minX) - 4
        guard let left = walk(column, row, -1, 0), let right = walk(Int(ink.maxX) + 4, row, 1, 0),
              let top = walk(column, row, 0, -1), let bottom = walk(column, Int(ink.maxY) + 4, 0, 1) else { return nil }
        return CGRect(x: left + 1, y: top + 1, width: right - left - 1, height: bottom - top - 1)
    }

    /// Рисунок, приведённый к 16×16: размер значка на сходство не влияет.
    func shape(_ place: CGRect, back: [Int]) -> [Double] {
        let side = max(place.width, place.height), from = CGPoint(x: place.midX - side / 2, y: place.midY - side / 2)
        return (0..<256).map { cell in
            let step = side / 16, x0 = from.x + Double(cell % 16) * step, y0 = from.y + Double(cell / 16) * step
            var sum = 0.0, count = 0.0
            for dy in 0..<4 { for dx in 0..<4 {
                let x = Int(x0 + (Double(dx) + 0.5) * step / 4), y = Int(y0 + (Double(dy) + 0.5) * step / 4)
                count += 1
                if x >= 0, y >= 0, x < width, y < height { sum += min(Double(Self.far(color(x, y), back)) / 128, 1) }
            } }
            return (sum / count * 100).rounded() / 100
        }
    }
}

func read(_ file: URL) throws {
    guard let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    let shot = try JSONDecoder().decode(Shot.self, from: Data(contentsOf: file.deletingPathExtension().appendingPathExtension("json")))
    let pixels = Pixels(image), scale = Double(image.width) / shot.width
    let lines = shot.texts.compactMap { words -> Line? in
        let area = CGRect(x: words.x * scale, y: words.y * scale, width: words.w * scale, height: words.h * scale)
        guard let ink = pixels.ink(area.insetBy(dx: -scale, dy: 0)) else { return nil }
        // Краска должна быть того же цвета, что у надписи, и занимать почти всю её ширину.
        let seen = zip(words.ink, ink.back).map { Int(Double($0) * words.alpha + Double($1) * (1 - words.alpha)) }
        // Закрытую надпись выдаёт чужая краска, которая тянется дальше её места.
        let beside = CGRect(x: area.minX - 2.5 * scale, y: area.minY, width: 1.5 * scale, height: area.height)
        guard pixels.isEven(beside, back: ink.back) else { return nil }
        // Нулевой размер: слова известны только от экранного диктора, без шрифта и цвета.
        guard words.size == 0 || Pixels.far(ink.color, seen) < 70, ink.place.width > area.width * 0.85 || words.text.count < 3 else { return nil }
        return Line(text: words.text, size: words.size, weight: words.weight,
                    x: ink.place.minX / scale, y: ink.place.minY / scale, w: ink.place.width / scale, h: ink.place.height / scale,
                    color: ink.color, back: ink.back,
                    box: pixels.box(ink.place, back: ink.back).map { Box(x: $0.minX / scale, y: $0.minY / scale, w: $0.width / scale, h: $0.height / scale) })
    }
    // Значок — рисунок внутри кнопки, где нет текста.
    let signs = shot.items.filter { $0.isButton && $0.w < 110 && $0.h < 90 }.compactMap { item -> Sign? in
        var area = CGRect(x: item.x, y: item.y, width: item.w, height: item.h).insetBy(dx: 3, dy: 3)
        let words = lines.filter { area.insetBy(dx: -4, dy: -4).contains(CGPoint(x: $0.x + $0.w / 2, y: $0.y + $0.h / 2)) }
        if let top = words.map(\.y).min() { area.size.height = top - 2 - area.minY }
        guard area.height > 12, let ink = pixels.ink(CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)),
              ink.place.width / scale < 48 else { return nil }
        return Sign(label: item.label, x: ink.place.minX / scale, y: ink.place.minY / scale, w: ink.place.width / scale,
                    h: ink.place.height / scale, color: ink.color, shape: pixels.shape(ink.place, back: ink.back))
    }
    let coder = JSONEncoder()
    coder.outputFormatting = [.prettyPrinted]
    try coder.encode(Seen(lines: lines, signs: signs)).write(to: file.deletingPathExtension().appendingPathExtension("seen.json"))
}

let files = try CommandLine.arguments.dropFirst().flatMap {
    try FileManager.default.contentsOfDirectory(at: URL(filePath: $0), includingPropertiesForKeys: nil)
}.filter { $0.pathExtension == "png" }
DispatchQueue.concurrentPerform(iterations: files.count) { place in
    do { try read(files[place]) } catch { print("[чтение] \(files[place].path()): \(error)") }
}
