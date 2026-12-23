import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

struct AirPlayRoutingTests {
    private func info(formats: [VideoFormat] = [], hls: URL? = nil) -> PlayerInfo {
        PlayerInfo(video: Video(id: "fixture", title: "fixture", channelTitle: "fixture"), formats: formats,
                   hlsURL: hls, dashURL: nil, captionTracks: [], trackingURLs: nil, endCards: [])
    }

    @Test func receiverGetsFileWithPictureAndSoundAndDoesNotLoop() async throws {
        let url = try #require(URL(string: "https://media.invalid/av.mp4"))
        let muxed = VideoFormat(label: "", width: 640, height: 360, fps: 30,
                                mimeType: "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", url: url)
        var silent = muxed
        silent.height = 1080
        silent.mimeType = "video/mp4; codecs=\"avc1.4d401e\""
        silent.url = url.appendingPathExtension("silent")
        let answer = info(formats: [silent, muxed])
        let replay = YouTubeReplay { _ in .init(status: 200) }
        let resolver = SourceResolver(session: replay.session) { client, _ in
            guard client == .startup else { throw APIError.unavailable("нет записи") }
            return answer
        }
        var request = SourceResolver.Request(video: "fixture")
        request.remotePlayback = true
        let found = try await resolver.resolve(request)
        #expect(found.url == url)

        // Приёмник отказал: тот же файл второй раз ему не отдаётся.
        var attempts = StreamAttempts()
        attempts.failed(found.key, playedFor: 0)
        request.excluded = attempts.excluded(strict: true)
        await #expect(throws: APIError.self) { try await resolver.resolve(request) }
        withExtendedLifetime(replay) {}
    }

    @Test func selectedRouteDoesNotStartCache() async throws {
        let master = try #require(URL(string: "https://media.invalid/master.m3u8"))
        let source = try #require(ResolvedStream(startup: info(hls: master)))
        #expect(await StreamCacheRouting.startSession(source, maxHeight: nil, audioOnly: false, externalPlayback: true) == nil)
    }
}
