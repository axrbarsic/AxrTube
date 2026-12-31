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
        let long = try FileManager.default.attributesOfItem(atPath: sound.path)[.size] as! Int / 2 * 1000 / rate, piece = given == nil ? 700 : 10000
        let parts = (0...(long - 1) / piece).map { folder.appending(path: "part\($0).mp4") }
        for (number, part) in parts.enumerated() {
            #expect(try await TaleFilm.draw(
                sound: sound, rate: rate, words: words, from: number * piece, to: (number + 1) * piece, out: part, isOn: { true }, onPart: { _ in }
            ))
        }
        #expect(try await TaleFilm.join(parts, piece: piece, sound: sound, rate: rate, to: out, isOn: { true }, onPart: { _ in }))
        let film = AVURLAsset(url: out), length = try await film.load(.duration).seconds
        print("видео \(length) с за \(ContinuousClock.now - from)")
        let picture = try #require(try await film.loadTracks(withMediaType: .video).first)
        #expect(try await picture.load(.naturalSize) == CGSize(width: 1080, height: 1080))
        #expect(try await film.loadTracks(withMediaType: .audio).count == 1)
        #expect(try frames(film, picture) == (long * 30 + 999) / 1000)
        let size = try FileManager.default.attributesOfItem(atPath: sound.path)[.size] as! Int
        #expect(abs(length - Double(size / 2) / Double(rate)) < 0.1)
    }

    /// Кадры на своих местах: через равные промежутки, без дыр на склейках.
    private func frames(_ film: AVAsset, _ track: AVAssetTrack) throws -> Int {
        let reader = try AVAssetReader(asset: film), output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ])
        reader.add(output)
        reader.startReading()
        var count = 0
        while let frame = output.copyNextSampleBuffer() {
            guard frame.imageBuffer != nil else { continue }
            #expect(abs(frame.presentationTimeStamp.seconds - Double(count) / 30) < 0.002)
            count += 1
        }
        return count
    }

    @Test func `остановили — видео нет`() async throws {
        let sound = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), out = sound.appendingPathExtension("mp4")
        try Data(count: 88200).write(to: sound)
        defer { try? FileManager.default.removeItem(at: sound) }
        let word = FilmWord(text: "Слово", at: 0, isJoined: false, startsParagraph: true)
        #expect(try await !TaleFilm.draw(sound: sound, rate: 44100, words: [word], from: 0, to: 1000, out: out, isOn: { false }, onPart: { _ in }))
        #expect(!FileManager.default.fileExists(atPath: out.path))
    }
}
