import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTube
@testable import AxrTubeCore

@Suite("Мелкие правила")
struct EverydayRulesTests {
    @Test(arguments: [
        ("Начало 1:23 и дальше", [83.0]), ("01:23:45", [5025]), ("0:00 А | 2:30 Б | 10:15 В", [0, 150, 615]),
        ("просто 42", []), ("12:345", []),
    ])
    func timestamps(text: String, expected: [Double]) {
        #expect(findTimestamps(in: text).map { Double($0.seconds) } == expected)
    }

    @Test(arguments: [
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", true), ("https://youtu.be/dQw4w9WgXcQ", true),
        ("https://m.youtube.com/watch?v=dQw4w9WgXcQ", true), ("https://www.youtube.com/shorts/dQw4w9WgXcQ", true),
        ("https://vimeo.com/123456789", false), ("https://www.youtube.com/channel/UCxxxxxx", false),
        ("https://www.youtube.com/watch?v=tooshort", false),
    ])
    func videoLinks(address: String, isVideo: Bool) throws {
        let id = YouTubeLinkHandler.videoID(from: try #require(URL(string: address)))
        #expect(id == (isVideo ? "dQw4w9WgXcQ" : nil))
    }

    @Test(arguments: AppSettings.VideoQuality.allCases)
    func qualitySurvivesRestart(quality: AppSettings.VideoQuality) throws {
        var settings = AppSettings()
        settings.preferredQuality = quality
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(restored.preferredQuality == quality)
        #expect((quality.maxHeight == nil) == (quality == .auto))
    }

    @Test func everySearchFilterIsSent() {
        #expect(SearchFilter.default.isDefault && SearchFilter.default.encodedParams() == nil)
        var filters: [SearchFilter] = []
        func add<Value>(_ path: WritableKeyPath<SearchFilter, Value>, _ values: [Value]) {
            for value in values {
                var filter = SearchFilter()
                filter[keyPath: path] = value
                if !filter.isDefault { filters.append(filter) }
            }
        }
        add(\.sortOrder, SearchFilter.SortOrder.allCases)
        add(\.uploadDate, SearchFilter.UploadDate.allCases)
        add(\.type, SearchFilter.VideoType.allCases)
        add(\.duration, SearchFilter.Duration.allCases)
        let sent = filters.compactMap { $0.encodedParams() }
        #expect(filters.count > 8 && Set(sent).count == filters.count)
    }

    @Test func phoneClientNamesRealSystem() {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        #expect(ClientProfile.iOS.userAgent.contains("\(system.majorVersion)_\(system.minorVersion)"))
        #expect(InnerTubeAPI.patience == 30)
    }
}

@Suite("Ссылки в тексте")
struct TimeLinkTests {
    @Test func addressesAndTimesBecomeLinks() {
        let text = TimeLink.text("С 1:23 см. https://example.com/a")
        #expect(text.runs.compactMap(\.link).map(\.absoluteString) == ["axrtube://seek/83", "https://example.com/a"])
        #expect(TimeLink.text("просто 42").runs.allSatisfy { $0.link == nil })
    }

    @Test func onlyOwnLinksSeek() throws {
        #expect(TimeLink.seconds(in: try #require(TimeLink.url(83))) == 83)
        #expect(TimeLink.seconds(in: try #require(URL(string: "https://seek/83"))) == nil)
    }
}
