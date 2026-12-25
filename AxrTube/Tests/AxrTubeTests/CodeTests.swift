import Foundation
import Testing
@testable import AxrModels
@testable import AxrTubeCore
@testable import AxrTube

@Suite("Бегущий код") @MainActor struct CodeTests {
    /// Настоящий код проекта: тот же, что попадёт в приложение.
    nonisolated static let library: CodeLibrary = {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return CodeLibrary(files.filter { $0.pathExtension == "swift" }.compactMap { file in
            (try? String(contentsOf: file, encoding: .utf8)).map { "\u{1}\(file.lastPathComponent)\n\($0)\n" }
        }.joined())
    }()

    private func inks(_ line: String) -> [String] { CodeLexer.words(line).flatMap(\.runs).map { "\($0.ink):\($0.text)" } }

    @Test func colorsSwift() {
        #expect(inks("let a = Image(\"x \\\" y\") // конец")
            == ["keyword:let", "plain:a", "sign:=", "type:Image", "sign:(", "string:\"x", "string:\\\"", "string:y\"", "sign:)", "comment://", "comment:конец"])
        #expect(inks("  view.run(0x1F, 2.5)") == ["plain:view", "sign:.", "call:run", "sign:(", "number:0x1F", "sign:,", "number:2.5", "sign:)"])
        #expect(inks("@State case .default") == ["keyword:@State", "keyword:case", "sign:.", "plain:default"])
        #expect(CodeLexer.words("    a  b").map(\.gap) == [4, 2])
        #expect(CodeLexer.words("float x = 1;", isQuoted: true).allSatisfy { $0.runs.allSatisfy { $0.ink == .string } })
    }

    /// Раскраска ничего не теряет ни в одной строке проекта.
    @Test func keepsEveryLetter() {
        let lines = Self.library.pieces.flatMap(\.lines)
        #expect(lines.count > 20_000)
        for line in lines {
            let words = CodeLexer.words(line)
            #expect(words.flatMap(\.runs).map(\.text).joined() == line.filter { !$0.isWhitespace })
            #expect(words.allSatisfy { $0.length <= CodeLexer.widestWord })
        }
    }

    @Test func nothingRepeatsUntilAllIsReadEvenAfterRestart() throws {
        let name = "axr-code-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let files = (0..<40).map { file in "\u{1}F\(file).swift\n" + (0..<8).map { "let v\($0) = \(file)" }.joined(separator: "\n") }
        let library = CodeLibrary(files.joined(separator: "\n"))
        #expect(library.pieces.count == 40)
        var heads: [String] = []
        for _ in 0..<4 {
            // Каждый запуск берёт десять кусков: по девять строк, девяносто строк впереди.
            let tape = CodeTape(library, saved: SavedValue("read", in: defaults))
            heads += tape.lines.filter { $0.words.first?.runs.first?.ink == .comment }.map { $0.words[1].runs[0].text }
        }
        #expect(heads.count == 40 && Set(heads).count == 40)
        #expect(CodeTape(library, saved: SavedValue("read", in: defaults)).lines.count >= CodeTape.ahead)
    }

    @Test func marksSurviveStorage() {
        let marks: Set<UInt32> = [0, 1, 4_000_000_000, 77]
        #expect(CodeTape.marks(CodeTape.data(marks)) == marks && CodeTape.marks(Data([1, 2])).isEmpty)
    }

    @Test func cursorReadsWordByWordWithoutEnd() throws {
        let reader = CodeReader()
        reader.start(CodeTape(Self.library, saved: nil))
        var spent = 0.0, passed = 0
        for _ in 0..<6000 {
            let before = (reader.line, reader.word), pause = try #require(reader.pause)
            #expect(0.05...0.6 ~= pause)
            spent += pause
            reader.step()
            #expect((reader.line, reader.word) > before)
            passed = reader.line
        }
        // Быстрее строки за полсекунды глаз не успел бы, медленнее полутора было бы скучно.
        #expect(0.4...1.5 ~= spent / Double(passed), "\(spent / Double(passed))")
    }

    @Test func pageHoldsCodeInsideTheScreen() throws {
        let tape = CodeTape(Self.library, saved: nil)
        for (style, width) in [(SheetStyle.codeStrip, 378.0), (.codeStage, 440)] {
            let page = try #require(tape.page(around: 40, width: width, scale: 1, style: style))
            #expect(page.covers(40, of: tape.count) && page.channels == 2 && page.pixels.count == page.pixelWidth * page.pixelHeight * 2)
            #expect(page.words.joined().allSatisfy { $0.minX >= 17 && $0.maxX <= width - 16 })
            #expect(page.pixelHeight * 3 < 16_384)
        }
    }

    @Test func codeBreathesLikeJelly() async throws {
        guard let stage = try await SheetTests.Stage(style: .codeStrip, script: CodeTape(Self.library, saved: nil), line: 20) else { return }
        await stage.play(60) { $0 / 12 % 2 == 0 ? 0.9 : 0.1 }
        #expect(stage.bend > 4 && stage.bend < 80)
        await stage.play(360) { _ in 0 }
        #expect(stage.bend < 0.5)
    }
}
