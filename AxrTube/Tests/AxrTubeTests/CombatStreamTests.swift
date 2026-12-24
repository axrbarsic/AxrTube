import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Боевой режим: голос, запас и эфир")
struct CombatStreamRulesTests {
    private let base = URL(string: "https://example.org/master.m3u8")!

    @Test func dubbedAndOriginalNeverShareCacheKey() {
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="233",LANGUAGE="es",NAME="Spanish - dubbed-auto",URI="itag/233/es"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="233",LANGUAGE="ru",NAME="Русский - original",URI="itag/233/ru"
        """
        let entries = HLSAudioVoice.entries(in: master, base: base)
        #expect(entries.map(\.isDubbed) == [true, false])
        #expect(entries.map(\.isOriginal) == [false, true])
        #expect(Set(HLSAudioVoice.keys(in: master, base: base).values) == ["itag233-es-dub", "itag233-ru-orig"])
    }

    @Test func singleVoiceKeepsLegacyKey() {
        let master = "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"233\",NAME=\"Default\",URI=\"itag/233/a\""
        #expect(Array(HLSAudioVoice.keys(in: master, base: base).values) == ["itag233"])
    }

    @Test func abandonedVideoFetchesOnlyInitialWindow() {
        let starts = (0..<2000).map { Double($0) * 5 }
        var window = CombatPrefetchWindow(), done = Set<Int>()
        while let next = window.next(cursor: 0, starts: starts, done: done, unavailable: []) { done.insert(next) }
        #expect(done == Set(0..<12))
    }

    @Test func windowGrowsToFiveMinutesAndSeekResetsIt() {
        var window = CombatPrefetchWindow()
        for index in 0...100 { window.served(index, duration: 5) }
        #expect(window.seconds == CombatPrefetchWindow.maximum)
        window.served(900, duration: 5)
        #expect(window.seconds == CombatPrefetchWindow.initial)
    }

    @Test func refillWaitsUntilReserveHalves() {
        let starts = (0..<200).map { Double($0) * 5 }
        var window = CombatPrefetchWindow()
        let done = Set(0..<12)
        #expect(window.next(cursor: 0, starts: starts, done: done, unavailable: []) == nil)
        #expect(window.next(cursor: 3, starts: starts, done: done, unavailable: []) == nil)
        #expect(window.next(cursor: 7, starts: starts, done: done, unavailable: []) == 12)
    }

    /// Вставка с 32-й по 88-ю секунду, сегменты по 5 секунд.
    @Test func skippedPartsAreNotFetched() {
        let durations = Array(repeating: 5.0, count: 40), starts = (0..<40).map { Double($0) * 5 }
        let parts = SkippedParts([60...88, 32...70])
        #expect(parts.ranges == [32...88])
        let skipped = parts.indices(starts: starts, durations: durations)
        // Крайние сегменты нужны: на них плеер входит во вставку и выходит из неё.
        #expect(skipped == Set(7..<17))
        #expect(SkippedParts([35...40]).indices(starts: starts, durations: durations).isEmpty)

        let heard = HLSCachingProxy.heardStarts(durations: durations, skipped: skipped)
        #expect(heard[7] == 35 && heard[17] == 35 && heard[18] == 40)
        var window = CombatPrefetchWindow(), done = skipped
        while let next = window.next(cursor: 0, starts: heard, done: done, unavailable: []) { done.insert(next) }
        // Минута звука, который действительно прозвучит.
        #expect(done.subtracting(skipped) == Set(0..<7).union(17..<22))
    }

    @Test func leapOverSkippedPartKeepsReserve() {
        var window = CombatPrefetchWindow()
        for index in 0...6 { window.served(index, duration: 5) }
        window.served(17, duration: 5, skipped: Set(7..<17))
        #expect(window.seconds == CombatPrefetchWindow.initial + 35)
        window.served(30, duration: 5, skipped: Set(7..<17))
        #expect(window.seconds == CombatPrefetchWindow.initial)
    }

    @Test func playerAsksLessBeforeSkippedPart() {
        let parts = SkippedParts([100...160])
        #expect(parts.forwardBuffer(at: 10, normal: 30) == 30)
        #expect(parts.forwardBuffer(at: 88, normal: 30) == 12)
        #expect(parts.forwardBuffer(at: 99.8, normal: 30) == 1)
        #expect(parts.forwardBuffer(at: 160.2, normal: 30) == 30)
        #expect(SkippedParts.none.forwardBuffer(at: 5, normal: 30) == 30)
    }

    private func live(from first: Int) -> String {
        "#EXTM3U\n#EXT-X-TARGETDURATION:5\n#EXT-X-MEDIA-SEQUENCE:\(first)\n"
            + (first..<(first + 30)).map { "#EXTINF:5.0,\nhttps://h/\($0).ts" }.joined(separator: "\n")
    }

    @Test func livePlaylistOpensGraduallyAndNeverRewinds() {
        var pacer = LivePlaylistPacer()
        let start = Date()
        func last(_ now: Date) -> String? { pacer.visible(now: now).split(separator: "\n").last.map(String.init) }
        pacer.install(live(from: 100), now: start)
        #expect(last(start) == "https://h/123.ts")
        #expect(last(start.addingTimeInterval(11)) == "https://h/125.ts")
        #expect(!pacer.needsFetch(now: start.addingTimeInterval(20)))
        #expect(pacer.needsFetch(now: start.addingTimeInterval(25)))
        pacer.install(live(from: 101), now: start.addingTimeInterval(25))
        #expect(last(start.addingTimeInterval(25)) == "https://h/125.ts")
    }

    @Test func retryBacksOffAndStopsEventually() {
        #expect((1...7).map(CombatRetryPolicy.delay) == [1, 2, 4, 8, 16, 30, 30])
        #expect(!CombatRetryPolicy.shouldGiveUp(attempt: 8))
        #expect(CombatRetryPolicy.shouldGiveUp(attempt: 9))
    }

    @Test func settingsFromVersionWithLanguageFilterStillLoad() throws {
        let old = Data(#"{"russianOnlySearchEnabled":true,"combatMode":true,"themeName":"Matrix"}"#.utf8)
        #expect(try JSONDecoder().decode(AppSettings.self, from: old).combatMode)
    }
}

@Suite("Боевой режим через прокси", .serialized)
struct CombatProxyTests {
    private func text(_ url: URL) async throws -> String {
        String(decoding: try await URLSession.shared.data(from: url).0, as: UTF8.self)
    }

    private func path(_ text: String, _ marker: String, last: Bool = false) -> String? {
        let all = text.components(separatedBy: "\n").filter { $0.hasPrefix("/") && $0.contains(marker) }
        return last ? all.last : all.first
    }

    @Test func servesChosenVoiceSurvivesDropAndReplaysWithoutNetwork() async throws {
        let origin = StreamTestOrigin()
        defer { origin.close() }
        let playlist = "\(origin.media)/itag/233/ru.m3u8"
        var media = "#EXTM3U\n#EXT-X-TARGETDURATION:5\n", files: [String: Data] = [:]
        for i in 0..<4 {
            let segment = "\(origin.cdn)/sq/\(i)/a.ts"
            media += "#EXTINF:5.0,\n\(segment)\n"
            files[segment] = Data(repeating: UInt8(i), count: 5_000)
        }
        files[playlist] = Data((media + "#EXT-X-ENDLIST\n").utf8)
        origin.serve(files)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-combat-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let proxy = HLSCachingProxy(cache: StreamSegmentCache(root: root), configuration: origin.configuration,
                                    estimateKey: "test.\(UUID().uuidString)")
        let video = "vid\(UUID().uuidString.prefix(6))"
        let track = CombatAudioTrack(url: URL(string: playlist)!, key: "itag233-ru-orig")
        func open(cacheOnly: Bool, startAt: Double = 0) async throws -> (URL, String) {
            let entry = try #require(await proxy.startSession(videoID: video, masterURL: track.url, headers: [:],
                preferredMaxHeight: nil, audioOnly: true, cacheOnly: cacheOnly, direct: track, startAt: startAt))
            let master = try await text(entry)
            #expect(!master.contains("RESOLUTION"))
            let list = try #require(path(master, "/pl/"))
            return (entry, try await text(URL(string: list, relativeTo: entry)!))
        }
        let (entry, list) = try await open(cacheOnly: false, startAt: 12)
        #expect(list.contains("TIME-OFFSET=12"))
        // Обрыв во время запроса: ответ приходит после возврата сети, а не ошибкой.
        origin.goOffline()
        let wanted = URL(string: try #require(path(list, "/seg/", last: true)), relativeTo: entry)!
        async let held = URLSession.shared.data(from: wanted)
        try await Task.sleep(for: .milliseconds(300))
        origin.serve(files)
        let (data, response) = try await held
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(data == files["\(origin.cdn)/sq/3/a.ts"])
        #expect(await proxy.savedCombatTrack(video: video, preferredLanguage: nil) == nil)

        let (again, fullList) = try await open(cacheOnly: false)
        for line in fullList.components(separatedBy: "\n") where line.hasPrefix("/") && line.contains("/seg/") {
            _ = try await URLSession.shared.data(from: URL(string: line, relativeTo: again)!)
        }
        #expect(await proxy.savedCombatTrack(video: video, preferredLanguage: nil) == track)
        #expect(await proxy.savedCombatTrack(video: video, preferredLanguage: "es") == nil)

        origin.goOffline()
        let (offline, saved) = try await open(cacheOnly: true)
        let first = try #require(path(saved, "/seg/"))
        let (bytes, status) = try await URLSession.shared.data(from: URL(string: first, relativeTo: offline)!)
        #expect((status as? HTTPURLResponse)?.statusCode == 200 && bytes == files["\(origin.cdn)/sq/0/a.ts"])
        await proxy.endSession()
    }

    /// Куски некуда записать: плеер получает звук, а качать вперёд впустую прокси не начинает.
    @Test func fullDiskStopsUselessPrefetch() async throws {
        let origin = StreamTestOrigin()
        defer { origin.close() }
        let playlist = "\(origin.media)/itag/233/ru.m3u8"
        var media = "#EXTM3U\n#EXT-X-TARGETDURATION:5\n", files: [String: Data] = [:]
        for i in 0..<9 {
            media += "#EXTINF:5.0,\n\(origin.cdn)/sq/\(i)/a.ts\n"
            files["\(origin.cdn)/sq/\(i)/a.ts"] = Data(repeating: UInt8(i), count: 5_000)
        }
        files[playlist] = Data((media + "#EXT-X-ENDLIST\n").utf8)
        origin.serve(files)
        // Папка внутри обычного файла: любая запись не удаётся.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("axr-full-\(UUID().uuidString)")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let proxy = HLSCachingProxy(cache: StreamSegmentCache(root: file.appendingPathComponent("a"), pinnedRoot: file.appendingPathComponent("b")),
                                    configuration: origin.configuration, estimateKey: "test.\(UUID().uuidString)")
        let track = CombatAudioTrack(url: URL(string: playlist)!, key: "itag233-ru-orig")
        let entry = try #require(await proxy.startSession(videoID: "full", masterURL: track.url, headers: [:],
                                                          preferredMaxHeight: nil, audioOnly: true, direct: track))
        let list = try #require(path(try await text(entry), "/pl/"))
        let segment = try #require(path(try await text(URL(string: list, relativeTo: entry)!), "/seg/"))
        let (data, _) = try await URLSession.shared.data(from: URL(string: segment, relativeTo: entry)!)
        #expect(data == files["\(origin.cdn)/sq/0/a.ts"])
        let id = try #require(await proxy.session?.id)
        #expect(await proxy.claimJob(session: id) == nil)
        await proxy.endSession()
    }
}
