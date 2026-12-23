import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

@Suite("Качества и восстановление") struct QualityTests {
    private let address = URL(string: "https://e.x/video/master.m3u8")!

    private func variants(_ lines: String...) -> [Int: String] {
        hlsVariants(in: "#EXTM3U\n" + lines.joined(separator: "\n"), address: address).mapValues(\.absoluteString)
    }

    @Test func addresses() {
        #expect(variants("#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1920x1080", "hd.m3u8",
                         "#EXT-X-STREAM-INF:RESOLUTION=1280x720", "", "https://cdn.x/720.m3u8")
            == [1080: "https://e.x/video/hd.m3u8", 720: "https://cdn.x/720.m3u8"])
        #expect(variants().isEmpty && hlsVariants(in: "", address: address).isEmpty)
    }

    @Test func h264IsPreferred() {
        let vp9 = #"#EXT-X-STREAM-INF:RESOLUTION=1920x1080,CODECS="vp09.00.41.08""#
        let avc = #"#EXT-X-STREAM-INF:RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2""#
        #expect(variants(vp9, "vp9", avc, "avc")[1080] == "https://e.x/video/avc")
        #expect(variants(avc, "avc", vp9, "vp9")[1080] == "https://e.x/video/avc")
        // Первой идёт оригинальная дорожка, перевод её не заменяет.
        #expect(variants(avc, "original", avc, "dubbed")[1080] == "https://e.x/video/original")
    }

    @Test func descriptionWithoutAddressIsSkipped() {
        #expect(variants("#EXT-X-STREAM-INF:RESOLUTION=1920x1080", "#EXT-X-ENDLIST", "stray.m3u8").isEmpty)
    }

    @Test func recordedMaster() throws {
        let text = String(decoding: try YouTubeReplay.fixture("plain-master.m3u8"), as: UTF8.self)
        #expect(hlsVariants(in: text, address: address)[1080] != nil)
    }

    // MARK: После неудачной смены качества

    private static let forbidden = NSError(domain: NSURLErrorDomain, code: -1102)
    private static let decoder = NSError(domain: "AVFoundationErrorDomain", code: -11833)
    private static let timeout = NSError(domain: NSURLErrorDomain, code: -1001)
    private static let status403 = NSError(domain: NSURLErrorDomain, code: -1011, userInfo: ["statusCode": 403])

    @Test(arguments: [
        (forbidden, AppSettings.VideoQuality.auto, false, QualityRecovery.anotherSource),
        (forbidden, .q720, false, .anotherSource), (status403, .auto, true, .anotherSource),
        (timeout, .q1080, false, .automaticQuality), (decoder, .auto, false, .limitedBitrate),
        (decoder, .auto, true, .giveUp), (timeout, .auto, false, .giveUp),
    ])
    func recovery(error: NSError, quality: AppSettings.VideoQuality, limited: Bool, expected: QualityRecovery) {
        #expect(QualityRecovery(after: error, quality: quality, alreadyLimited: limited) == expected)
    }

    @Test(arguments: [(1080, AppSettings.VideoQuality.q1080 as AppSettings.VideoQuality?), (144, .q144), (1088, nil), (0, nil)])
    func qualityByHeight(height: Int, quality: AppSettings.VideoQuality?) {
        #expect(AppSettings.VideoQuality.from(height: height) == quality)
    }
}
