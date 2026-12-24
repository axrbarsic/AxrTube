import CoreGraphics
import Foundation
import ImageIO
import Metal
import Testing
@testable import AxrTubeCore
@testable import AxrTube

@Suite("Монолит стенограммы") @MainActor struct WallTests {
    nonisolated static let strip = WallPlan.Area(size: CGSize(width: 408, height: 240), corner: CGSize(width: 74, height: 38))
    nonisolated static let stage = WallPlan.Area(size: CGSize(width: 440, height: 860), corner: CGSize(width: 94, height: 48))
    nonisolated static let speech = """
    Сегодня разберём, почему новая модель GPT справляется с длинными задачами лучше прежних. Раньше она теряла нить \
    рассуждения уже на десятом шаге, а теперь держит план в голове и сама себя проверяет. Это не магия. Просто её учили \
    не угадывать ответ, а искать его. И вот что интересно: чем сложнее вопрос, тем заметнее разница между поколениями. \
    Посмотрим на примере достопримечательностей, которые мы просили описать.
    """

    static func script(pace: Double = 2.6, repeats: Int = 12) -> SpokenTranscript {
        let words = (0..<repeats).flatMap { _ in speech.split(separator: " ").map(String.init) }
        return SpokenTranscript(cues: words.enumerated().map {
            CaptionCue(startTime: Double($0.offset) / pace, endTime: Double($0.offset + 1) / pace, text: $0.element)
        })
    }

    /// Ни одно слово не потеряно, а на каждом экране текст занимает всё место до краёв.
    @Test(arguments: [strip, stage]) func fillsEveryPageToTheEdges(area: WallPlan.Area) throws {
        let transcript = Self.script(), plan = WallPlan(transcript, area: area)
        #expect(plan.words.map(\.text) == transcript.lines.flatMap(\.words).map(\.text))
        #expect(plan.pages.flatMap { Array($0.words) } == Array(plan.words.indices))
        for page in plan.pages {
            #expect(page.rows.flatMap { Array($0.words) } == Array(page.words))
            let stretch = area.height / page.rows.reduce(0) { $0 + $1.fontSize }
            if page != plan.pages.last { #expect(stretch > 0.8 && stretch < 1.3, "\(stretch)") }
            for size in page.rows.map(\.fontSize) { #expect(size > area.fontSize * 0.45 && size < area.fontSize * 2.3, "\(size)") }
        }
    }

    /// Размер букв зависит от того, сколько говорят: быстрая речь мельче.
    @Test func quickSpeechIsSmaller() {
        func size(_ pace: Double) -> CGFloat {
            let rows = WallPlan(Self.script(pace: pace), area: Self.strip).pages.dropLast().flatMap(\.rows)
            return rows.reduce(0) { $0 + $1.fontSize } / CGFloat(rows.count)
        }
        #expect(size(4.5) < size(1.4) * 0.85)
    }

    @Test func strangeTranscriptsDoNotBreakIt() {
        for texts in [[], ["Да."], [String(repeating: "ы", count: 90)], ["\u{200B}"]] as [[String]] {
            let plan = WallPlan(SpokenTranscript(cues: texts.map { CaptionCue(startTime: 1, endTime: 2, text: $0) }), area: Self.strip)
            #expect(plan.words.count == texts.count && plan.page(at: 0) == 0)
            for page in plan.pages { #expect(WallInk(page, of: plan, scale: 3) != nil) }
        }
        #expect(!WallPlan(Self.script(), area: .init(size: .zero)).pages.isEmpty)
    }

    /// Слова растут от голоса и пальца, но строка остаётся во всю ширину, а экран во всю высоту.
    @Test func breathingNeverLeavesGaps() throws {
        let plan = WallPlan(Self.script(), area: Self.strip)
        var wall = WallState()
        wall.open(page: 0)
        wall.touch(CGPoint(x: 200, y: 100))
        for frame in 0..<600 {
            let time = Double(frame) / 120
            wall.say(plan.word(at: time), page: 0)
            wall.advance(by: 1.0 / 120, swing: Float(sin(time * 20) * 0.5))
            let cells = wall.cells(0, of: plan)
            for row in plan.pages[0].rows {
                let first = cells[row.words.lowerBound].place, last = cells[row.words.upperBound - 1].place
                #expect(abs(first.minX - WallPlan.Area.side) < 0.01 && abs(last.maxX - WallPlan.Area.side - row.width) < 0.01)
            }
            #expect(abs((cells.last?.place.maxY ?? 0) - Self.strip.size.height + WallPlan.Area.edge) < 0.01)
        }
    }

    /// От кадра к кадру ничего не прыгает, в том числе при смене экрана. Новый экран не налезает на прежний.
    @Test(arguments: [1.0, -1.0]) func pagesChangeSmoothly(way: Double) throws {
        let plan = WallPlan(Self.script(), area: Self.strip), from = way > 0 ? 1 : 2, to = way > 0 ? 2 : 1
        var wall = WallState(), last: [CGRect]?, farthest: CGFloat = 0
        wall.open(page: from)
        wall.say(plan.pages[from].words.upperBound - 1, page: from)
        for _ in 0..<120 { wall.advance(by: 1.0 / 120, swing: 0) }
        wall.say(plan.pages[to].words.lowerBound, page: to)
        for _ in 0..<120 {
            wall.advance(by: 1.0 / 120, swing: 0)
            let cells = wall.cells(to, of: plan).map(\.place)
            if let last { farthest = max(farthest, zip(last, cells).map { abs($0.minY - $1.minY) }.max() ?? 0) }
            if wall.leaving != nil {
                let old = wall.cells(from, of: plan).map(\.place)
                let (upper, lower) = way > 0 ? (old, cells) : (cells, old)
                #expect((upper.map(\.maxY).max() ?? 0) <= (lower.map(\.minY).min() ?? 0) + 9)
            }
            last = cells
        }
        #expect(farthest < 12 && wall.leaving == nil, "\(farthest)")
    }

    @Test func settlesInSilence() {
        let plan = WallPlan(Self.script(), area: Self.strip)
        var wall = WallState()
        wall.open(page: 0)
        for word in 0..<5 { wall.say(word, page: 0); wall.advance(by: 0.03, swing: 0.4) }
        #expect(!wall.isSettled)
        for _ in 0..<360 { wall.advance(by: 1.0 / 120, swing: 0) }
        #expect(wall.isSettled && wall.cells(0, of: plan)[4].spoken > 0.99)
    }

    /// Экран сменяется в срок: слово, которое звучит, всегда на виду.
    @Test func spokenWordIsAlwaysOnThePage() {
        let plan = WallPlan(Self.script(), area: Self.strip)
        for step in 0..<4000 {
            let time = Double(step) * 0.03
            guard let word = plan.word(at: time) else { continue }
            let page = plan.page(at: time)
            #expect(plan.pages[page].words.contains(word) || plan.pages[page].words.lowerBound == word + 1)
        }
    }

    /// Рисует на видеочипе. С `WALL_SHOTS` сохраняет кадры в эту папку.
    @Test(arguments: [("strip", strip, FogPalette.matrix), ("stage", stage, .matrix), ("dark", strip, .dark), ("light", strip, .light)])
    func drawsText(name: String, area: WallPlan.Area, palette: FogPalette) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try await WallRenderer(device: device), plan = WallPlan(Self.script(), area: area), scale = 3
        for page in 0..<3 { renderer.show(try #require(WallInk(plan.pages[page], of: plan, scale: CGFloat(scale))), as: page) }
        let width = Int(area.size.width) * scale, height = Int(area.size.height) * scale
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        info.usage = .renderTarget
        info.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: info))
        var wall = WallState(), fog = FogState(), spent: [Double] = []
        wall.open(page: 0)
        let turn = plan.words[plan.pages[1].words.lowerBound].start - 0.2
        for frame in 0..<Int((turn + 1.5) * 120) {
            let time = Double(frame) / 120, loud = Float(0.45 + 0.4 * sin(time * 16) * cos(time * 5))
            wall.say(plan.word(at: time), page: min(plan.page(at: time), 2))
            fog.advance(by: 1.0 / 120, bars: [loud], wave: [0, 0], isPlaying: true, calm: false)
            wall.advance(by: 1.0 / 120, swing: fog.swing)
            let wanted = [2.0, 2.2, 2.4, turn + 0.2, turn + 0.4, turn + 0.6, turn + 1.2].firstIndex { Int($0 * 120) == frame }
            guard wanted != nil || frame % 10 == 0 else { continue }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            spent.append(await withCheckedContinuation { done in
                renderer.draw(wall, plan: plan, voice: fog, palette: palette, into: pass) { buffer in
                    buffer.addCompletedHandler { done.resume(returning: $0.gpuEndTime - $0.gpuStartTime) }
                }
            })
            if let wanted, let folder = ProcessInfo.processInfo.environment["WALL_SHOTS"] {
                try Self.save(texture, to: URL(filePath: folder).appending(path: "\(name)-\(wanted).png"))
            }
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        #expect(Set(stride(from: 1, to: bytes.count, by: 4).map { bytes[$0] / 16 }).count > 6)
        print("WALL \(name) chip ms:", (spent.sorted()[spent.count / 2] * 1000))
    }

    private static func save(_ texture: any MTLTexture, to file: URL) throws {
        let width = texture.width, height = texture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        let canvas = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)
        let image = try #require(canvas?.makeImage())
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(target, image, nil)
        CGImageDestinationFinalize(target)
    }
}
