import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("HLS из прямых файлов", .serialized)
struct DirectFileHLSTests {
    private func box(_ type: String, _ body: [UInt8]) -> [UInt8] { be(body.count + 8, 4) + Array(type.utf8) + body }
    private func be(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8((value >> (8 * (count - 1 - $0))) & 0xFF) } }
    private func file(_ sizes: [Int], pad: Int = 40) -> [UInt8] {
        let refs = sizes.flatMap { be($0, 4) + be(5000, 4) + be(0, 4) }
        return box("ftyp", [1, 2, 3, 4]) + box("moov", Array(repeating: 0, count: pad))
            + box("sidx", be(0, 4) + be(1, 4) + be(1000, 4) + be(0, 4) + be(0, 4) + be(0, 2) + be(sizes.count, 2) + refs)
    }
    private func format(_ mime: String, _ url: String, height: Int = 0, voice: String? = nil) -> VideoFormat {
        var f = VideoFormat(label: "", width: height * 16 / 9, height: height, fps: 30, mimeType: mime, url: URL(string: url), bitrate: 48_000)
        f.audioTrackID = voice
        return f
    }

    @Test func indexGivesContiguousRanges() {
        let head = file([100, 200])
        guard case .index(let index) = DirectFileHLS.parse(Data(head)) else { Issue.record("нет индекса"); return }
        #expect(index.initLength == 12 + 48)
        #expect(index.segments.map(\.range) == [head.count...(head.count + 99), (head.count + 100)...(head.count + 299)])
        #expect(index.segments.map(\.duration) == [5, 5])
    }

    @Test func truncatedIndexAsksForExactLength() {
        let head = file(Array(repeating: 10, count: 900))
        #expect(DirectFileHLS.parse(Data(head.prefix(4096))) == .needs(head.count))
        #expect(DirectFileHLS.parse(Data("<!DOCTYPE html>".utf8)) == .unsupported)
        #expect(DirectFileHLS.parse(Data()) == .unsupported)
    }

    @Test func originalVoiceIsDefaultAndNeverSharesKeyWithDub() throws {
        let h = "https://cdn.example.org/videoplayback?"
        let master = try #require(DirectFileHLS.master(formats: [
            format("audio/mp4; codecs=\"mp4a.40.5\"", h + "itag=139&xtags=acont%3Ddubbed-auto%3Alang%3Des", voice: "es.10"),
            format("audio/mp4; codecs=\"mp4a.40.5\"", h + "itag=139&xtags=acont%3Doriginal%3Alang%3Dru", voice: "ru.4"),
            format("video/mp4; codecs=\"avc1.4D401E\"", h + "itag=134", height: 360),
        ]))
        let base = URL(fileURLWithPath: "/")
        #expect(HLSCachingProxy.audioRendition(in: master, base: base, group: "139")?.absoluteString.contains("original") == true)
        #expect(Set(HLSAudioVoice.keys(in: master, base: base).values) == ["file139-es-dub", "file139-ru-orig"])
        #expect(HLSPlaylistText.variants(in: master, base: base).map(\.height) == [360])
    }

    /// Повторяет сбой из истории: мастер есть, а звуковая дорожка отвечает ошибкой.
    /// `filesOnly`: HLS у ролика нет совсем, прокси сразу собирает его из файлов.
    @Test(arguments: [false, true]) func rejectedRenditionSwitchesToFiles(filesOnly: Bool) async throws {
        let origin = StreamTestOrigin(); defer { origin.close() }
        let audio = "\(origin.cdn)/videoplayback?itag=139", video = "\(origin.cdn)/videoplayback?itag=134"
        let head = file([100]), start = head.count
        let gone = "\(origin.media)/itag/233/a.m3u8", picture = "\(origin.media)/itag/230/v.m3u8"
        let hls = "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"233\",NAME=\"a\",DEFAULT=YES,URI=\"\(gone)\"\n"
            + "#EXT-X-STREAM-INF:BANDWIDTH=9,CODECS=\"avc1.4D401E\",RESOLUTION=640x360,AUDIO=\"233\"\n\(picture)\n"
        var files = ["\(origin.media)/m.m3u8": Data(hls.utf8), gone: Data(), picture: Data()]
        for url in [audio, video] {
            files[url + "&range=0-4095"] = Data(head)
            files[url + "&range=0-59"] = Data(head.prefix(60))
            files[url + "&range=\(start)-\(start + 99)"] = Data(repeating: 7, count: 100)
        }
        origin.serve(files)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-files-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let proxy = HLSCachingProxy(cache: StreamSegmentCache(root: root), configuration: origin.configuration,
                                    estimateKey: "test.\(UUID().uuidString)")
        let master = DirectFileHLS.master(formats: [format("audio/mp4; codecs=\"mp4a.40.5\"", audio),
                                                    format("video/mp4; codecs=\"avc1.4D401E\"", video, height: 360)])
        let entry = try #require(await proxy.startSession(videoID: "v", masterURL: URL(string: filesOnly ? audio : "\(origin.media)/m.m3u8")!,
                                                          headers: [:], preferredMaxHeight: 360, fileMaster: master, filesOnly: filesOnly))
        let (data, _) = try await URLSession.shared.data(from: entry)
        let paths = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines).compactMap { line -> String? in
            line.hasPrefix("/") ? line : line.components(separatedBy: "URI=\"").dropFirst().first?.components(separatedBy: "\"").first
        }
        #expect(paths.count == 2)
        for path in paths {
            let url = try #require(URL(string: path, relativeTo: entry))
            let (list, response) = try await URLSession.shared.data(from: url)
            #expect((response as? HTTPURLResponse)?.statusCode == 200)
            let segment = try #require(String(decoding: list, as: UTF8.self).components(separatedBy: .newlines).first { $0.hasPrefix("/") })
            let (bytes, _) = try await URLSession.shared.data(from: URL(string: segment, relativeTo: entry)!)
            #expect(bytes == Data(repeating: 7, count: 100))
        }
        await proxy.endSession()
    }
}
