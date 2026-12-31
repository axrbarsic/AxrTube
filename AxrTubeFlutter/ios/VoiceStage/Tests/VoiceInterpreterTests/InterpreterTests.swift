import Foundation
import Testing
import VoiceInterpreter

@Suite struct InterpreterTests {
    @Test func `без моделей честно отказывается`() async {
        #expect(await Interpreter().translate(folder: "/нет", language: "en", texts: ["Hello"]) == nil)
    }

    /// Модели весят десятки мегабайт, поэтому проверка идёт там, где они есть: `AXR_MODELS=<папка> swift test`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AXR_MODELS"] != nil))
    func `переводит с английского и с испанского`() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["AXR_MODELS"]), interpreter = Interpreter()
        let english = try #require(await interpreter.translate(folder: folder, language: "en", texts: ["Good morning, my friend.", "I love coffee."]))
        #expect(english.count == 2 && english[1].contains("кофе"))
        let spanish = try #require(await interpreter.translate(folder: folder, language: "es", texts: ["Me gusta el café."]))
        #expect(spanish[0].contains("кофе"))
        let back = try #require(await interpreter.translate(folder: folder, language: "ru", to: "en", texts: ["Я люблю кофе."]))
        #expect(back[0].lowercased().contains("coffee"))
        interpreter.rest()
        #expect(await interpreter.translate(folder: folder, language: "en", texts: ["Coffee"])?.count == 1)
    }
}
