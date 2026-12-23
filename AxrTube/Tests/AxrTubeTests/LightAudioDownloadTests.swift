import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Свайп влево в боевом режиме: звук качается целиком, переживает обрывы и играет без сети.
@Suite("Звук, скачанный заранее", .serialized)
struct LightAudioDownloadTests {
    @MainActor
    private final class Bench {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let origin = StreamTestOrigin()
        let cache: StreamSegmentCache
        let library: PinnedStreamLibrary
        let proxy: HLSCachingProxy
        let completer: PinnedStreamCompleter
        let video = Video(id: "light", title: "Ролик", channelTitle: "Канал", duration: 30)

        init() {
            cache = StreamSegmentCache(root: root.appendingPathComponent("c"), pinnedRoot: root.appendingPathComponent("p"))
            library = PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache)
            // Как на телефоне в боевом режиме: обычные загрузки запрещены.
            proxy = HLSCachingProxy(cache: cache, configuration: origin.configuration, estimateKey: "t.\(UUID())",
                                    policy: { .combat })
            completer = PinnedStreamCompleter(cache: cache, proxy: proxy, configuration: origin.configuration,
                                              network: { (true, true) })
        }

        deinit { origin.close(); try? FileManager.default.removeItem(at: root) }

        func track(_ version: String) -> CombatAudioTrack {
            CombatAudioTrack(url: URL(string: "\(origin.media)/itag/233/\(version).m3u8")!, key: "itag233")
        }

        func segment(_ version: String, _ index: Int) -> String { "\(origin.cdn)/\(version)/\(index).aac" }

        func serve(_ version: String, segments: Range<Int>) {
            let list = (0..<6).map { "#EXTINF:5,\n\(segment(version, $0))" }.joined(separator: "\n")
            var files = [track(version).url.absoluteString: Data("#EXTM3U\n\(list)\n#EXT-X-ENDLIST\n".utf8)]
            for index in segments { files[segment(version, index)] = Data(repeating: UInt8(index), count: 100) }
            origin.serve(files)
        }

        func resolve(_ version: String) async {
            let track = track(version)
            await completer.setLightResolver { _, _ in [track] }
        }

        /// Одна попытка, без ожидания цикла.
        func attempt() async -> PinnedStreamCompleter.Outcome {
            guard let pin = await cache.pinGeneration(video.id) else { return .failed }
            let library = library
            return await completer.completeLight(video.id, pin: pin) { id, pin, progress, complete in
                await library.update(id, progress: progress, isComplete: complete, expectedPin: pin)
            }
        }
    }

    @Test @MainActor func survivesDropAndPlaysOffline() async throws {
        let bench = Bench()
        #expect(await bench.library.pin(bench.video, progress: 0, isComplete: false, light: true))
        #expect(bench.library.pendingLightAudio == ["light"])
        await bench.resolve("a")

        // Сеть отдала начало и пропала.
        bench.serve("a", segments: 0..<3)
        #expect(await bench.attempt() == .deferred)
        #expect(bench.library.entry("light")?.isComplete == false)
        #expect(await bench.proxy.pinnedCombatTrack(video: "light", requireComplete: true) == nil)
        let kept = await bench.cache.cachedIndices(video: "light", rendition: "itag233")

        // Вернулась: адреса заново не нужны, уже скачанное не перекачивается.
        await bench.completer.setLightResolver { _, _ in Issue.record("лишний запрос адресов"); return [] }
        bench.serve("a", segments: 0..<6)
        #expect(await bench.attempt() == .complete)
        #expect(kept.isSubset(of: await bench.cache.cachedIndices(video: "light", rendition: "itag233")))
        #expect(bench.library.entry("light")?.isComplete == true)
        #expect(bench.library.entry("light")?.isAudioOnly == true)

        bench.origin.goOffline()
        #expect(await bench.proxy.pinnedCombatTrack(video: "light", requireComplete: true)?.key == "itag233")
        #expect(await bench.proxy.savedCombatTrack(video: "light", preferredLanguage: nil)?.key == "itag233")
    }

    @Test @MainActor func listeningCountsTowardDownload() async throws {
        let bench = Bench(), track = bench.track("a")
        await bench.cache.storeNamed(try JSONEncoder().encode(track), video: "light", name: CombatAudioTrack.fileName)
        await bench.cache.storeSegment(Data([9]), video: "light", rendition: "itag233", index: 0)
        #expect(await bench.library.pin(bench.video, progress: 0, isComplete: false, light: true))
        await bench.resolve("a")
        bench.serve("a", segments: 1..<6)
        #expect(await bench.attempt() == .complete)
        #expect(await bench.cache.segment(video: "light", rendition: "itag233", index: 0) == Data([9]))
    }

    @Test @MainActor func unfinishedVideoSaveBecomesLight() async {
        let bench = Bench()
        #expect(await bench.library.pin(bench.video, progress: 0, isComplete: false))
        #expect(bench.library.pendingLightAudio.isEmpty)
        await bench.library.makeLight("light")
        #expect(bench.library.pendingLightAudio == ["light"])
        #expect(await bench.completer.isLight("light"))
        // Запись переживает перезапуск приложения.
        let reopened = PinnedStreamLibrary(fileURL: bench.root.appendingPathComponent("pins.json"), cache: bench.cache)
        #expect(reopened.pendingLightAudio == ["light"])
    }

    @Test func requestedTrackHasNoReserveLimit() {
        let starts = (0..<1000).map { Double($0) * 5 }
        var window = CombatPrefetchWindow(), done = Set<Int>()
        window.isUnlimited = true
        while let next = window.next(cursor: 0, starts: starts, done: done, unavailable: []) { done.insert(next) }
        #expect(done.count == 1000)
    }

    @Test func piecesGoOneByOneUntilReserveExists() {
        #expect(HLSCachingProxy.isStarved(cursor: 0, count: 10, done: []))
        #expect(HLSCachingProxy.isStarved(cursor: 4, count: 10, done: [4, 5, 7]))
        #expect(!HLSCachingProxy.isStarved(cursor: 4, count: 10, done: [4, 5, 6]))
        #expect(!HLSCachingProxy.isStarved(cursor: 9, count: 10, done: [9]))
    }

    // MARK: Лёгкий ответ

    private static let blocked = Data(#"{"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm you’re not a bot"}}"#.utf8)

    @Test func refusalOfOneClientIsNotFinal() async throws {
        let body = try YouTubeReplay.fixture("plain-player-iOS.json")
        let replay = YouTubeReplay { request in
            let client = request.value(forHTTPHeaderField: "X-YouTube-Client-Name")
            return .init(body: client == "101" ? Self.blocked : body)
        }
        let info = try await InnerTubeAPI(authToken: nil, session: replay.session(policy: .combat))
            .fetchAudioPlayerInfo(videoId: "plain")
        #expect(info.hlsURL != nil || !info.formats.isEmpty)
        #expect(replay.requested.filter { $0.query?.contains("fields=") != true }.map(\.absoluteString) == [])
    }

    @Test func refusalOfEveryClientNamesTheReason() async {
        let replay = YouTubeReplay { _ in .init(body: Self.blocked) }
        await #expect {
            _ = try await InnerTubeAPI(authToken: nil, session: replay.session).fetchAudioPlayerInfo(videoId: "plain")
        } throws: { error in
            if case APIError.ipBlocked = error { true } else { false }
        }
    }

    @Test func lostNetworkDoesNotTryOtherClients() async {
        let replay = YouTubeReplay { _ in nil }
        await #expect(throws: URLError.self) {
            try await InnerTubeAPI(authToken: nil, session: replay.session).fetchAudioPlayerInfo(videoId: "plain")
        }
        #expect(replay.requested.count == 1)
    }
}

extension LightAudioDownloadTests {
    /// Фоновая загрузка при отказе не спрашивает YouTube от имени аккаунта.
    @Test func backgroundDownloadNeverUsesAccount() async {
        let signed = Locked(false)
        let replay = YouTubeReplay { request in
            if request.value(forHTTPHeaderField: "Authorization") != nil { signed.value = true }
            return .init(body: Data(#"{"playabilityStatus":{"status":"ERROR","reason":"нет"}}"#.utf8))
        }
        _ = try? await InnerTubeAPI(authToken: "token", session: replay.session).fetchAudioPlayerInfo(videoId: "plain", asAccount: false)
        #expect(!replay.requested.isEmpty && !signed.value)
    }
}
