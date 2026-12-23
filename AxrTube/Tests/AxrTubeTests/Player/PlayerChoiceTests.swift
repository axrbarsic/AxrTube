import AVFoundation
import Foundation
import Testing
@testable import AxrModels
@testable import AxrTube
@testable import AxrTubeCore

@Suite("Звуковая дорожка и качество")
struct PlayerChoiceTests {
    private func chosen(_ renditions: [SoundRendition], wanted: String? = nil, phone: [String] = []) -> String? {
        AudioTrackChoice.automatic(AudioTrackChoice.tracks(renditions), wanted: wanted, phone: phone)?.languageCode
    }

    private let dubbed = [
        SoundRendition(language: "en", isDefault: true, isDub: true),
        SoundRendition(language: "ko", isMain: true),
        SoundRendition(language: "ru", isDub: true),
    ]

    @Test func originalIsTheAuthorsTrackEvenWhenDubIsDefault() {
        #expect(AudioTrackChoice.tracks(dubbed).filter(\.isOriginal).map(\.languageCode) == ["ko"])
        #expect(chosen(dubbed, wanted: "original") == "ko")
    }

    @Test func savedChoiceThenPhoneThenOriginal() {
        #expect(chosen(dubbed, wanted: "en", phone: ["ru-RU"]) == "en")
        #expect(chosen(dubbed, wanted: "ja", phone: ["ru-RU"]) == "ko")
        #expect(chosen(dubbed, phone: ["ja", "ru-RU"]) == "ru")
        #expect(chosen(dubbed) == "ko")
        #expect(chosen([SoundRendition(language: "de")], wanted: "en") == "de")
        #expect(chosen([]) == nil)
    }

    @Test func similarCodesAreDifferentLanguages() {
        let tracks = [SoundRendition(language: "fil"), SoundRendition(language: "fi", isDub: true)]
        #expect(chosen(tracks, wanted: "fi-FI") == "fi")
        #expect(chosen([SoundRendition(language: "de"), SoundRendition(language: "en-US")], wanted: "en") == "en-US")
    }

    @Test func repeatedLanguageKeepsUniqueIDs() {
        let tracks = AudioTrackChoice.tracks([SoundRendition(language: "en"), SoundRendition(language: "en")])
        #expect(Set(tracks.map(\.id)).count == 2)
    }

    @Test func onlyPlayableFormatsAreOffered() {
        func format(_ height: Int, _ type: String, bitrate: Int = 1) -> VideoFormat {
            VideoFormat(label: "\(height)", width: 0, height: height, fps: 30, mimeType: type,
                        url: URL(string: "https://example.com/\(height)"), bitrate: bitrate)
        }
        let offered = QualityLimits.choices([
            format(360, "video/mp4; codecs=\"avc1.4d\""), format(1080, "video/webm; codecs=\"vp9\""),
            format(720, "video/mp4; codecs=\"av01.0\"", bitrate: 9), format(720, "video/mp4; codecs=\"avc1.4d\""),
        ])
        #expect(offered.map(\.height) == [720, 720, 360])
        #expect(offered.first?.mimeType.contains("avc1") == true)
    }

    @Test @MainActor func limitGrowsWithHeightAndCanBeRemoved() {
        let rates = [144, 360, 480, 720, 1080, 1440, 2160].map(QualityLimits.peakBitRate)
        #expect(rates == rates.sorted() && rates[0] > 0)
        let item = AVPlayerItem(asset: AVMutableComposition())
        item.limitQuality(to: 720)
        #expect(item.preferredMaximumResolution.height == 720 && item.preferredPeakBitRate > 0)
        item.limitQuality(to: nil)
        #expect(item.preferredMaximumResolution == .zero && item.preferredPeakBitRate == 0)
    }
}
