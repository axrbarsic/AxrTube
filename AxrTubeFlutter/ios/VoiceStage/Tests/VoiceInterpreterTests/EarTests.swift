import Foundation
import Testing
import VoiceInterpreter

@Suite struct EarTests {
    private final class Heard: @unchecked Sendable {
        var words = "", place = 0.0
    }

    @Test func `без файла и без моделей честно отказывается`() async {
        let ear = Ear(), nowhere = URL(filePath: "/нет.m4a")
        #expect(await ear.language(of: nowhere, folder: "/нет") == nil)
        #expect(await ear.hear(nowhere, folder: "/нет", model: "en", language: "en") { _, _ in } == false)
    }

    /// Нужны модели и звук с английской речью: `AXR_EARS=<папка> AXR_SPEECH=<файл> swift test`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AXR_EARS"] != nil && ProcessInfo.processInfo.environment["AXR_SPEECH"] != nil))
    func `узнаёт язык и слышит слова со временем`() async throws {
        let about = ProcessInfo.processInfo.environment
        let folder = try #require(about["AXR_EARS"]), file = URL(filePath: try #require(about["AXR_SPEECH"]))
        let ear = Ear(), heard = Heard()
        #expect(await ear.language(of: file, folder: folder) == "en")
        let isWhole = await ear.hear(file, folder: folder, model: "en-es-it-pt", language: "en") { heard.words += $0; heard.place = $1 }
        #expect(isWhole)
        let lines = heard.words.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false) }
        #expect(lines.count > 100 && lines.allSatisfy { $0.count == 4 })
        let starts = lines.compactMap { Int($0[0]) }
        #expect(starts.count == lines.count && starts == starts.sorted())
        #expect(Double(starts.last ?? 0) / 1000 < heard.place)
        if let path = about["AXR_HEARD"] { try heard.words.write(toFile: path, atomically: true, encoding: .utf8) }
    }
}
