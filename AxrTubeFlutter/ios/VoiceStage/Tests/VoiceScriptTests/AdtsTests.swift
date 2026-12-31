import AVFoundation
import Testing
@testable import VoiceScript

@Suite struct AdtsTests {
    @Test func `фраза для телевизора сжата и читается обратно`() throws {
        let rate = 44100, seconds = 4
        let sound = (0..<rate * seconds).map { place in
            Int16(12000 * sin(Double(place) * 0.03) * sin(Double(place) / 9000))
        }
        let packed = try #require(Adts.pack(sound, rate: rate))
        #expect(packed.count < 20000, "около трёх килобайт на секунду речи")
        let place = FileManager.default.temporaryDirectory.appending(path: "axr-adts-\(UUID().uuidString).aac")
        defer { try? FileManager.default.removeItem(at: place) }
        try packed.write(to: place)
        let file = try AVAudioFile(forReading: place)
        #expect(file.fileFormat.sampleRate == 22050)
        #expect(abs(Double(file.length) / 22050 - Double(seconds)) < 0.2)
        #expect(Adts.pack([], rate: rate) == nil)
        // Пример для проверки на настоящем телевизоре.
        if let copy = ProcessInfo.processInfo.environment["AXR_ADTS"] { try packed.write(to: URL(filePath: copy)) }
    }

    @Test func `телевизору готовят дальше, а сам звук здесь не хранят`() {
        let script = Script((0..<200).map { Phrase(at: Double($0) * 4, end: Double($0 + 1) * 4, text: "Двадцать букв фразы.") }, ahead: 240)
        var last = 0
        while let task = script.task(at: 0) {
            script.keep(task, Array(repeating: 1, count: 1300), rate: 1000, spent: 0.1, isKept: false)
            last = task.index
        }
        #expect(last == 60)
        #expect(script.span(last).at == 240)
        let first = script.due(at: 0.01)
        #expect(first?.length == 1.3 && first?.sound.isEmpty == true)
    }

    @Test func `паузы внутри фразы находятся, а тишина по краям нет`() {
        func tone(_ milliseconds: Int, _ level: Int16) -> [Int16] { (0..<(milliseconds * 16)).map { $0 % 2 == 0 ? level : -level } }
        let sound = tone(50, 0) + tone(300, 8000) + tone(200, 10) + tone(300, 8000) + tone(50, 0) + tone(100, 8000) + tone(90, 0)
        #expect(Script.gaps(sound, rate: 16_000) == [350, 550])
    }
}
