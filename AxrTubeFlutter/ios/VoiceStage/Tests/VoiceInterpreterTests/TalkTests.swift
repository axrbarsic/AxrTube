import Foundation
import Testing
@testable import VoiceInterpreter

/// Проба на настоящем звуке: `AXR_TALK="папка моделей|модель людей|звук f32|тот же звук файлом"`.
/// Модель людей открывается, если рядом есть `libaxr_voices.dylib`.
@Suite struct TalkTests {
    private final class Tin: Mic, @unchecked Sendable {
        private var left: ArraySlice<Float>
        init(_ sound: [Float]) { left = sound[...] }
        func next() -> [Float]? {
            defer { left = left.dropFirst(1_600) }
            return Array(left.prefix(1_600))
        }
        var isAlive: Bool { !left.isEmpty }
        let level: Float = 0.5, lost = 0
        func mute(_ isMuted: Bool) {}
        func finish() { left = [] }
        func close() {}
    }

    private static let about = ProcessInfo.processInfo.environment["AXR_TALK"].map { $0.split(separator: "|").map(String.init) }

    private func order(_ about: [String]) -> TalkOrder {
        TalkOrder(folder: about[0], languages: "en=en-es-it-pt ru=en-ru-uk", people: about[1], patience: 900, isQuiet: false, withoutNoise: true)
    }

    private func sound(_ path: String) throws -> [Float] {
        try Data(contentsOf: URL(filePath: path)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    @Test(.enabled(if: about != nil)) func `слышит слова и людей, фразу можно сохранить`() async throws {
        let about = try #require(Self.about), sound = try sound(about[2])
        let (stream, tell) = AsyncStream.makeStream(of: TalkNews.self)
        let talk = Talk(mic: { _ in Tin(sound) }) { tell.yield($0) }
        talk.start(order(about))
        var lines = "", people = false
        for await news in stream {
            switch news {
            case .listening(let know): people = know
            case .lines(let more): lines += more
            case .level: break
            case .over(let why):
                #expect(why == nil)
                tell.finish()
            }
        }
        print(lines)
        #expect(people && !lines.isEmpty)
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/фраза.wav")
        #expect(talk.keep(from: 0, to: 1_000, file))
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test(.enabled(if: about != nil)) func `в ролике слышит, кто говорит`() async throws {
        let about = try #require(Self.about)
        final class Notes: @unchecked Sendable { var all = "", place = 0 }
        let notes = Notes(), clock = ContinuousClock.now
        let isWhole = await Crowd().hear(URL(filePath: about[3]), model: about[1]) { (notes.all, notes.place) = (notes.all + $0, $1) }
        print("до \(notes.place) мс за \(ContinuousClock.now - clock)")
        #expect(isWhole && notes.all.contains("turn") && notes.place > 0)
    }

    @Test func `без моделей не падает, а говорит почему`() async {
        let (stream, tell) = AsyncStream.makeStream(of: TalkNews.self)
        let talk = Talk(mic: { _ in Tin([]) }) { tell.yield($0) }
        talk.start(order(["/нет", "/нет"]))
        for await news in stream {
            #expect(news == .over(why: "распознавание не открылось"))
            break
        }
        #expect(await Crowd().hear(URL(filePath: "/нет"), model: "/нет") { _, _ in } == false)
    }
}
