import AVFoundation
import Foundation
import Testing
import TaleFilm

@Suite struct TaleFilmTests {
    /// Свой голос и слова можно дать через `AXR_TALE=<папка>`: sound.pcm (44100, моно) и words.tsv; там же останется видео.
    @Test func `видео квадратное, той же длины, что и голос`() async throws {
        let given = ProcessInfo.processInfo.environment["AXR_TALE"].map { URL(filePath: $0) }
        let folder = given ?? FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { if given == nil { try? FileManager.default.removeItem(at: folder) } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sound = folder.appending(path: "sound.pcm"), out = folder.appending(path: "out.mp4"), rate = 44100
        var words = (0..<8).map { FilmWord(text: ["Привет,", "مرحبا", "速い"][$0 % 3], at: Double($0) / 5, isJoined: $0 % 3 == 2, startsParagraph: $0 == 4) }
        if given == nil {
            let tone = (0..<rate * 2).map { Int16(sin(Double($0) / 20) * 9000) }
            try tone.withUnsafeBytes { Data($0) }.write(to: sound)
        } else {
            words = try String(contentsOf: folder.appending(path: "words.tsv"), encoding: .utf8).split(separator: "\n").map {
                let parts = $0.split(separator: "\t")
                return FilmWord(text: String(parts[3]), at: Double(parts[0])! / 1000, isJoined: parts[1] == "1", startsParagraph: parts[2] == "1")
            }
        }
        let from = ContinuousClock.now
        #expect(try await TaleFilm.make(sound: sound, rate: rate, words: words, to: out, isOn: { true }, onPart: { _ in }))
        let film = AVURLAsset(url: out), length = try await film.load(.duration).seconds
        print("видео \(length) с за \(ContinuousClock.now - from)")
        let picture = try #require(try await film.loadTracks(withMediaType: .video).first)
        #expect(try await picture.load(.naturalSize) == CGSize(width: 1080, height: 1080))
        #expect(try await film.loadTracks(withMediaType: .audio).count == 1)
        let size = try FileManager.default.attributesOfItem(atPath: sound.path)[.size] as! Int
        #expect(abs(length - Double(size / 2) / Double(rate)) < 0.1)
    }

    @Test func `остановили — видео нет`() async throws {
        let sound = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), out = sound.appendingPathExtension("mp4")
        try Data(count: 88200).write(to: sound)
        defer { try? FileManager.default.removeItem(at: sound) }
        let word = FilmWord(text: "Слово", at: 0, isJoined: false, startsParagraph: true)
        #expect(try await !TaleFilm.make(sound: sound, rate: 44100, words: [word], to: out, isOn: { false }, onPart: { _ in }))
        #expect(!FileManager.default.fileExists(atPath: out.path))
    }
}
