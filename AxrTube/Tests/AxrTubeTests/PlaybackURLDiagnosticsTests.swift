import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Безопасные сводки об адресах потока")
struct PlaybackURLDiagnosticsTests {
    @Test("stream diagnostics omit signed path and query values")
    func streamSummaryIsSafe() throws {
        let url = try #require(URL(string:
            "https://rr1---sn-secret.googlevideo.com/videoplayback/private/path/file.mp4?rqh=1&pot=SECRET_TOKEN&sig=SECRET_SIGNATURE&expire=999999"
        ))
        let summary = PlaybackURLDiagnostics.safeSummary(url)

        #expect(summary.contains("host=googlevideo.com"))
        #expect(summary.contains("ext=mp4"))
        #expect(summary.contains("rqh"))
        #expect(summary.contains("pot"))
        #expect(!summary.contains("SECRET"))
        #expect(!summary.contains("private/path"))
        #expect(!summary.contains("999999"))
        #expect(!summary.contains("rr1---sn-secret"))
    }
}
