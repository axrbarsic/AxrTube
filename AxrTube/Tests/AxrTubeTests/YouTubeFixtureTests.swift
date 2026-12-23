import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Записанные ответы YouTube")
struct YouTubeFixtureTests {
    private func hasFile(_ kind: String, _ info: PlayerInfo) -> Bool {
        info.formats.contains { $0.url != nil && $0.mimeType.hasPrefix(kind + "/mp4") && !$0.mimeType.contains(", ") }
    }

    @Test func visionOSGivesHLSAndFiles() async throws {
        let info = try await YouTubeReplay.playerInfo(client: "visionOS")
        #expect(info.hlsURL?.path == "/fixture/plain/master.m3u8")
        #expect(hasFile("audio", info) && hasFile("video", info))
        #expect(DirectFileHLS.master(formats: info.formats)?.contains("RESOLUTION=1920x1080") == true)
    }

    @Test func iOSGivesFilesWithoutHLS() async throws {
        let info = try await YouTubeReplay.playerInfo(client: "iOS")
        #expect(info.hlsURL == nil && hasFile("audio", info))
    }

    @Test func mobileWebGivesOnlyMuxedFile() async throws {
        let info = try await YouTubeReplay.playerInfo(client: "MWEB")
        #expect(info.hlsURL == nil && !hasFile("audio", info) && info.bestMuxedDownloadURL != nil)
    }

    @Test(arguments: ["Android", "AndroidVR", "TVEmbedded"])
    func refusalsAreErrors(client: String) async throws {
        await #expect(throws: (any Error).self) { try await YouTubeReplay.playerInfo(client: client) }
    }

    @Test func dubbedVideoKeepsOriginalAsMainVoice() async throws {
        let master = try YouTubeReplay.fixture("dubbed-master.m3u8")
        let base = URL(string: "https://manifest.googlevideo.com/fixture/dubbed/master.m3u8")!
        let voices = HLSAudioVoice.entries(in: String(decoding: master, as: UTF8.self), base: base)
        #expect(voices.count > 10)
        let info = try await YouTubeReplay.playerInfo("dubbed", client: "visionOS")
        let files = try #require(DirectFileHLS.master(formats: info.formats))
        let main = files.components(separatedBy: "\n").filter { $0.contains("DEFAULT=YES") }
        #expect(!main.isEmpty && main.allSatisfy { $0.contains("- original") })
    }

    @Test(arguments: ["audio", "video"])
    func recordedFileHeadHasIndex(kind: String) throws {
        guard case .index(let index) = DirectFileHLS.parse(try YouTubeReplay.fixture("plain-\(kind)-head.bin")) else {
            Issue.record("индекс не разобран"); return
        }
        #expect(index.initLength > 0 && index.segments.count > 50)
        #expect(abs(index.segments.map(\.duration).reduce(0, +) - 634.6) < 1)
    }
}
