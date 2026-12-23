import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("AxrTube feed Shorts presentation")
struct FeedShortsPresentationTests {
    private func video(_ id: String, duration: TimeInterval, isShort: Bool) -> Video {
        Video(id: id, title: id, channelTitle: "Channel", duration: duration, isShort: isShort)
    }

    @Test("Show Shorts is on by default and persists both values")
    func settingDefaultAndRoundTrip() throws {
        var settings = AppSettings()
        #expect(settings.showShorts)

        settings.showShorts = true
        let enabled = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(enabled.showShorts)

        settings.showShorts = false
        let disabled = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(!disabled.showShorts)
    }

    @Test("Filtering uses explicit isShort metadata, never duration")
    func filterHasNoDurationFalsePositive() {
        let ordinaryTwentySecondVideo = video("ordinary", duration: 20, isShort: false)
        let explicitlyMarkedLongShort = video("short", duration: 240, isShort: true)

        let hidden = FeedCatalogPolicy.visibleVideos(
            [ordinaryTwentySecondVideo, explicitlyMarkedLongShort],
            showShorts: false
        )
        #expect(hidden.map(\.id) == ["ordinary"])

        let shown = FeedCatalogPolicy.visibleVideos(
            [ordinaryTwentySecondVideo, explicitlyMarkedLongShort],
            showShorts: true
        )
        #expect(shown.map(\.id) == ["ordinary", "short"])
    }

    @Test("Visible catalogue compacts invalid and duplicate identities without empty slots")
    func visibleCatalogueHasStableUniqueIDs() {
        let first = video("stable", duration: 60, isShort: false)
        var richerDuplicate = video("stable", duration: 60, isShort: false)
        richerDuplicate.publishedTimeText = "сегодня"
        let invalid = video("", duration: 60, isShort: false)
        let other = video("other", duration: 60, isShort: false)

        let visible = FeedCatalogPolicy.visibleVideos(
            [first, invalid, richerDuplicate, other],
            showShorts: true
        )

        #expect(visible.map(\.id) == ["stable", "other"])
        #expect(visible.first?.publishedTimeText == "сегодня")
        #expect(Set(visible.map(\.id)).count == visible.count)
    }

    @Test("One compact setting controls Search, Media Library, and Downloads")
    func unifiedCompactCardPolicy() {
        for context in [
            VideoCardCatalogContext.search,
            .mediaLibrary,
            .downloads,
        ] {
            #expect(VideoCardLayoutPolicy.variant(
                for: context,
                compactCards: true
            ) == .compact)
            #expect(VideoCardLayoutPolicy.variant(
                for: context,
                compactCards: false
            ) == .regular)
        }
        #expect(VideoCardLayoutPolicy.variant(
            for: .standard,
            compactCards: true
        ) == .regular)
    }

    @Test("Active Downloads Now Playing card is always regular")
    func activeDownloadCardException() {
        #expect(VideoCardLayoutPolicy.variant(
            for: .downloads,
            compactCards: true,
            isActiveNowPlaying: false
        ) == .compact)
        for compactCards in [false, true] {
            #expect(VideoCardLayoutPolicy.variant(
                for: .downloads,
                compactCards: compactCards,
                isActiveNowPlaying: true
            ) == .regular)
        }
    }

    @Test("Compact setting persists after settings recreation")
    func compactSettingRoundTrip() throws {
        var settings = AppSettings()
        settings.compactSearchCards = false
        let regular = try JSONDecoder().decode(
            AppSettings.self,
            from: JSONEncoder().encode(settings)
        )
        #expect(!regular.compactSearchCards)

        settings.compactSearchCards = true
        let compact = try JSONDecoder().decode(
            AppSettings.self,
            from: JSONEncoder().encode(settings)
        )
        #expect(compact.compactSearchCards)
    }
}
