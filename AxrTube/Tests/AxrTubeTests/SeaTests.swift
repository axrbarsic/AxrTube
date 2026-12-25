import Foundation
import Metal
import Testing
@testable import AxrModels
@testable import AxrTubeCore
@testable import AxrTube

@Suite("Море слов") @MainActor struct SeaTests {
    private nonisolated static let strip = SeaScene(window: SIMD2(410, 240)), stage = SeaScene(window: SIMD2(440, 900))

    /// Любая фраза помещается на экран, и искр хватает каждому слову.
    @Test(arguments: [strip, stage]) func phraseFitsTheSky(scene: SeaScene) throws {
        for words in ["Да.", "Вы можете поддержать это видео лайком и подпиской на канал сегодня вечером, друзья",
                      "Достопримечательностигородаисторического"] {
            let line = try #require(SpokenTranscript(cues: [CaptionCue(startTime: 0, endTime: 4, text: words)]).lines.first)
            let text = try #require(SeaText(line, scene: scene)), half = scene.window.x / 2
            #expect(text.sparks.count == SeaText.sparkCount && text.centers.count == line.words.count)
            #expect(text.sparks.allSatisfy { abs($0.x) <= half && $0.y <= scene.horizon && $0.y > -scene.deck })
            let owners = Dictionary(grouping: text.sparks) { Int($0.w) }.mapValues(\.count)
            #expect(owners.count == line.words.count && owners.values.allSatisfy { $0 > 150 }, "\(owners)")
        }
    }

    @Test func emptyPhraseIsRefused() {
        let blank = SpokenLine(id: 0, words: [SpokenWord(text: "\u{200B}", start: 0)])
        #expect(SeaText(blank, scene: Self.strip) == nil)
    }

    @Test func phrasesTakeTurnsAndTheSeaCalms() {
        var sea = SeaState()
        let first = sea.raise(), second = sea.raise()
        #expect(first != second && sea.flocks[first].fallen == 0 && sea.flocks[second].fallen < 0 && !sea.isSettled)
        sea.say(2)
        for _ in 0..<600 { sea.advance(by: 1.0 / 120) }
        #expect(abs(sea.flocks[second].word - 2) < 0.01 && sea.flocks[first].fallen > 4 && sea.isSettled)
        sea.touch(at: .zero)
        #expect(!sea.isSettled)
    }

    /// Искры складываются в свою фразу, а отпущенные возвращаются в воду. На 60 кадрах так же, как на 120.
    @Test(arguments: [60.0, 120]) func sparksGatherAndFall(rate: Double) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try await SeaRenderer(device: device), scene = Self.strip
        let line = SheetTests.script.lines[3], text = try #require(SeaText(line, scene: scene))
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FogRenderer.pixelFormat, width: 410, height: 240, mipmapped: false)
        info.usage = .renderTarget
        info.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: info))
        var sea = SeaState(), fog = FogState()

        func play(_ seconds: Double) async {
            for _ in 0..<Int(seconds * rate) {
                fog.advance(by: 1 / rate, bars: [0.05], wave: [0, 0], bands: [Float](repeating: 0.1, count: 24), isPlaying: true, calm: false)
                sea.advance(by: 1 / rate)
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].storeAction = .store
                await withCheckedContinuation { done in
                    renderer.draw(sea, voice: fog, palette: .matrix, scene: scene, pixels: SIMD2(410, 240), into: pass) { buffer in
                        buffer.addCompletedHandler { _ in done.resume() }
                    }
                }
            }
        }

        let flock = sea.raise()
        renderer.show(text, as: flock)
        await play(2)
        func gathered() -> Double {
            let near = zip(renderer.places(flock), text.sparks).filter { abs($0.x - $1.x) < 8 && abs($0.y - $1.y) < 8 }.count
            return Double(near) / Double(SeaText.sparkCount)
        }
        #expect(gathered() > 0.95, "\(gathered())")
        _ = sea.raise()
        await play(4)
        #expect(gathered() < 0.1, "\(gathered())")
        #expect(renderer.places(flock).allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    private func lines(_ words: [(String, Double)]) -> [SpokenLine] {
        SpokenTranscript(cues: [CaptionCue(startTime: words[0].1, endTime: 60, text: words.map(\.0).joined(separator: " "), wordTimes: words.map(\.1))]).lines
    }

    /// Фраза собрана к первому слову, стоит целой до последнего и распадается прежде, чем придёт следующая.
    @Test func phraseStandsUntilItIsRead() throws {
        let spoken = lines([("Сегодня", 2), ("я", 2.5), ("покажу", 2.8), ("этот", 3.2), ("телефон", 3.6), ("внутри.", 4), ("Поехали", 8), ("дальше!", 8.5)])
        #expect(spoken.count == 2)
        #expect(SeaCue.at(1, in: spoken) == SeaCue() && SeaCue.at(1.6, in: spoken) == SeaCue(line: 0, word: nil))
        #expect([2.1, 2.6, 4.1].map { SeaCue.at($0, in: spoken).word } == [0, 1, 5])
        #expect(SeaCue.at(6, in: spoken) == SeaCue() && SeaCue.at(7.6, in: spoken).line == 1 && SeaCue.at(30, in: spoken) == SeaCue())
        #expect(SeaCue.at(5, in: []) == SeaCue())
    }

    /// Даже в скороговорке последнее слово успевает прозвучать, а между фразами есть миг распада.
    @Test func quickSpeechKeepsTheOrder() {
        let words = (0..<60).map { ("слово\($0)", Double($0) * 0.18) }, spoken = lines(words)
        #expect(spoken.count > 3)
        for index in spoken.indices.dropLast() {
            let last = spoken[index].words.last?.start ?? 0
            #expect(SeaCue.fall(index, spoken) > last && SeaCue.fall(index, spoken) < SeaCue.rise(index + 1, spoken))
            #expect(SeaCue.rise(index + 1, spoken) <= spoken[index + 1].start)
        }
    }

    /// Убранный «Ковёр» мог остаться в настройках телефона.
    @Test func removedCarpetFallsBackToJelly() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"transcriptStyle":"carpet"}"#.utf8))
        #expect(settings.transcriptStyle == .sheet)
        let styles = sequence(first: AppSettings.TranscriptStyle.sheet, next: \.next).prefix(5)
        #expect(Array(styles) == [.sheet, .sea, .wall, .code, .sheet])
    }
}
