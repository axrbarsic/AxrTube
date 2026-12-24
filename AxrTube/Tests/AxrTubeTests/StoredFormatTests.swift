import Foundation
import Testing
@testable import AxrModels
@testable import AxrTubeCore

/// Формат данных, которые уже лежат на телефоне. Меняться он не должен:
/// прочитанное и записанное снова обязано совпасть с образцом до ключа.
@Suite("Формат сохранённых данных")
struct StoredFormatTests {
    private func object(_ data: Data) throws -> NSObject {
        try #require(JSONSerialization.jsonObject(with: data) as? NSObject)
    }

    private func keepsFormat<T: Codable>(_ type: T.Type, _ json: String) throws {
        let source = Data(json.utf8)
        let copy = try JSONEncoder().encode(JSONDecoder().decode(T.self, from: source))
        #expect(try object(copy) == object(source))
    }

    static let settings = """
    {"settingsVersion":6,"preferredQuality":"1440p","playbackSpeed":1.75,"autoplayEnabled":false,
     "subtitlesLanguage":"uk","backgroundPlaybackEnabled":false,"airPlayMixesWithOtherAudio":true,
     "landscapeAlwaysPlay":true,"pipEnabled":false,"miniPlayerEnabled":false,"seekBackSeconds":15,
     "seekForwardSeconds":45,"controlsHideTimeout":7,"videoGravityMode":"fill","loopEnabled":true,
     "shuffleEnabled":true,"queueShuffleEnabled":true,"compactThumbnails":true,
     "compactSearchCards":true,"compactMediaLibraryCards":true,"oscilloscopeEnabled":true,"scopeStyle":"beam","hideShorts":true,
     "hideLiveShorts":true,"hideVideoPremieres":true,"showMovies":true,"hideWatched":true,"combatCovers":false,"greenCovers":false,"spokenTranscript":false,"transcriptStyle":"calm",
     "themeName":"SignalMap","appearance":"matrix","prefetchUpNextEnabled":true,"dataSaver":"off",
     "combatMode":true,"watchLaterAutoDownload":false,"deleteSavedAfterWatching":true,
     "newsAutoDownload":false,"newsSkippedChannels":{"UC3":"Три"},
     "historyState":"disabled","sponsorBlockEnabled":false,
     "sponsorBlockActions":["music_offtopic","skip"],"sponsorBlockMinSegmentDuration":2.5,
     "sponsorBlockExcludedChannels":{"UC1":"Один"},"blockedChannels":{"UC2":"Два"},
     "preferredAudioLanguage":"ru","preferredCaptionLanguage":"en","audioOnlyMode":true,
     "offlineAutoSaveMode":"audio","offlineStorageLimitMB":2048,"downloadsWiFiOnly":true,
     "lowBandwidthAudioMode":true,"experimentalEDRPressGlowEnabled":false,"dynamicIslandMode":"off"}
    """

    @Test func settingsKeepEveryKey() throws { try keepsFormat(AppSettings.self, Self.settings) }

    /// Испорченное или незнакомое поле не должно сбрасывать остальные.
    @Test(arguments: ["preferredQuality", "playbackSpeed", "sponsorBlockActions", "dataSaver"])
    func oneBrokenSettingDoesNotResetOthers(key: String) throws {
        var raw = try #require(JSONSerialization.jsonObject(with: Data(Self.settings.utf8)) as? [String: Any])
        raw[key] = ["мусор": 1]
        let settings = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(settings.seekBackSeconds == 15 && settings.appearance == .matrix && settings.combatMode)
        #expect(settings.sponsorBlockExcludedChannels == ["UC1": "Один"])
    }

    @Test func emptySettingsAreDefaultsOfAnOldInstall() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(settings.settingsVersion == 0)
        #expect(settings.sponsorBlockEnabled && settings.sponsorAction(for: .sponsor) == .skip)
        #expect(settings.seekBackSeconds == 10 && settings.seekForwardSeconds == 30 && settings.backgroundPlaybackEnabled)
        #expect(settings.activeSponsorCategories == [.sponsor, .selfPromo, .interaction, .intro, .preview, .musicOfftopic])
    }

    @Test func videoKeepsEveryKey() throws {
        try keepsFormat(Video.self, """
        {"id":"abcdefghijk","title":"Название","channelTitle":"Канал","channelId":"UC1","description":"Текст",
         "thumbnailURL":"https://i.ytimg.com/a.jpg","duration":61.5,"viewCount":12,"publishedAt":700000000,
         "publishedTimeText":"2 дня назад","publicationDateStatus":"unavailable","isLive":true,"isUpcoming":true,
         "isShort":true,"hasPortraitThumbnail":true,"watchProgress":0.5,"playlistId":"PL","playlistIndex":3,
         "badges":["4K"],"notInterestedToken":"a","dontLikeToken":"b","hideChannelToken":"c",
         "channelAvatarURL":"https://yt3.ggpht.com/a"}
        """)
        var local = Video(id: "a", title: "", channelTitle: "")
        local.localFileURL = URL(fileURLWithPath: "/tmp/a.mp4")
        #expect(!String(decoding: try JSONEncoder().encode(local), as: UTF8.self).contains("local"))
    }

    @Test func smallRecordsKeepEveryKey() throws {
        try keepsFormat(Channel.self, #"{"id":"UC1","title":"К","description":"о","thumbnailURL":"https://a/b","subscriberCount":"5","isSubscribed":true}"#)
        try keepsFormat(PlaylistInfo.self, #"{"id":"PL","title":"С","videoCount":4,"thumbnailURL":"https://a/b"}"#)
        try keepsFormat(Chapter.self, #"{"id":"8D5A2B7E-6A44-4E9B-9C1F-2C6E8B0F1A11","title":"Г","startTime":12}"#)
        try keepsFormat(LocalChannel.self, #"{"id":"UC1","title":"К","thumbnailURL":"https://a/b","addedAt":700000000}"#)
        try keepsFormat(SearchHistoryEntry.self, #"{"query":"кот","timestamp":700000000}"#)
        try keepsFormat(RSSFeedInfo.self, #"{"id":"8D5A2B7E-6A44-4E9B-9C1F-2C6E8B0F1A11","title":"Л","feedURL":"https://a/b","isActive":false,"addedAt":700000000}"#)
        try keepsFormat(SponsorSegment.self, #"{"id":"8D5A2B7E-6A44-4E9B-9C1F-2C6E8B0F1A11","start":1,"end":2,"category":"poi_highlight"}"#)
        try keepsFormat(VideoStateStore.State.self, #"{"position":5,"watchedFraction":0.5,"duration":10,"updatedAt":700000000,"isCompleted":false}"#)
    }

    @Test func oldPositionRecordIsStillRead() throws {
        let state = try JSONDecoder().decode(VideoStateStore.State.self, from: Data(#"{"position":95,"watchedFraction":0.96,"timestamp":700000000}"#.utf8))
        #expect(state.duration == 0 && state.isCompleted)
        #expect(state.updatedAt == Date(timeIntervalSinceReferenceDate: 700_000_000))
    }

    @Test(arguments: [
        (SearchFilter(), nil),
        (SearchFilter(sortOrder: .viewCount), "CAM="),
        (SearchFilter(uploadDate: .thisWeek), "EgIIAw=="),
        (SearchFilter(sortOrder: .uploadDate, uploadDate: .today, type: .video, duration: .long), "CAISBggCEAEYAw=="),
    ] as [(SearchFilter, String?)])
    func searchFilterCode(filter: SearchFilter, code: String?) { #expect(filter.encodedParams() == code) }

    // Каждое хранилище: записать, открыть заново, не смешать с чужим, пережить мусор.
    private func suite() -> String { "saved-\(UUID().uuidString)" }

    @Test func storesReopenWithTheirData() async {
        let name = suite(), other = suite(), video = Video(id: "abcdefghijk", title: "Т", channelTitle: "К")
        await CurrentQueueStore(suiteName: name).append(video)
        await SearchHistoryStore(suiteName: name).add("кот")
        await LocalSubscriptionStore(suiteName: name).follow(LocalChannel(id: "UC1", title: "К"))
        await VideoStateStore(suiteName: name).save(videoId: video.id, position: 30, duration: 100)
        #expect(await CurrentQueueStore(suiteName: name).videos == [video])
        #expect(await SearchHistoryStore(suiteName: name).all.map(\.query) == ["кот"])
        #expect(await LocalSubscriptionStore(suiteName: name).isFollowing("UC1"))
        #expect(await VideoStateStore(suiteName: name).state(for: video.id)?.position == 30)
        #expect(await CurrentQueueStore(suiteName: other).videos.isEmpty)
        #expect(await SearchHistoryStore(suiteName: other).all.isEmpty)
    }

    @Test func storesUseTheKeysAlreadyOnThePhone() async {
        let name = suite(), defaults = UserDefaults(suiteName: name)!
        defaults.set(Data(#"[{"query":"кот","timestamp":700000000}]"#.utf8), forKey: "axr_search_history")
        defaults.set(Data(#"{"UC1":{"id":"UC1","title":"К","addedAt":700000000}}"#.utf8), forKey: "axr_local_subscriptions")
        defaults.set(Data(#"{"v":{"position":5,"watchedFraction":0.5}}"#.utf8), forKey: "axr_video_states")
        defaults.set(Data("мусор".utf8), forKey: "axr_queue")
        #expect(await SearchHistoryStore(suiteName: name).all.count == 1)
        #expect(await LocalSubscriptionStore(suiteName: name).isFollowing("UC1"))
        #expect(await VideoStateStore(suiteName: name).state(for: "v")?.position == 5)
        #expect(await CurrentQueueStore(suiteName: name).videos.isEmpty)
    }
}
