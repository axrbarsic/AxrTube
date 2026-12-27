import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

@Suite("Подготовленные ролики") struct PreloadCacheTests {
    private static let next = NextInfo(relatedVideos: [], likeStatus: .like, chapters: [])
    private static let tracking = PlaybackTrackingURLs(
        playbackURL: URL(string: "https://e.x/playback")!, watchtimeURL: URL(string: "https://e.x/watchtime")!
    )

    private let folder = URL.temporaryDirectory.appending(path: "preload-\(UUID().uuidString)")

    private func cache(_ replay: YouTubeReplay = YouTubeReplay { _ in nil }, disk: VideoDiskCache? = nil) -> VideoPreloadCache {
        VideoPreloadCache(api: InnerTubeAPI(authToken: nil, session: replay.session),
                          sponsorBlock: SponsorBlockService(session: replay.session), disk: disk ?? VideoDiskCache(folder: folder))
    }

    private func signedIn(_ generation: UInt64) -> AuthSessionSnapshot {
        .init(generation: generation, phase: .signedIn, accessToken: "token", sapisid: nil)
    }

    @Test func savedPartsAreIndependent() async throws {
        let cache = cache(), player = try await YouTubeReplay.playerInfo(client: "visionOS")
        #expect(await cache.prepared("a").summary == "")
        await cache.save(player, for: "a")
        await cache.save(Self.next, for: "a")
        let ready = await cache.prepared("a")
        #expect(ready.player != nil && ready.next?.isStale == false && ready.endCards == nil && ready.segments == nil)
        await cache.forgetPlayer("a")
        #expect(await cache.prepared("a").player == nil)
        #expect(await cache.prepared("a").next != nil)
    }

    /// После перезапуска сведения показываются сразу, но помечены устаревшими.
    @Test func diskAnswersAreStale() async {
        // Ждать надо очередь того же экземпляра, который пишет: у нового она своя и пустая.
        let disk = VideoDiskCache(folder: folder), first = cache(disk: disk)
        await first.save([SponsorSegment(start: 1, end: 2, category: .sponsor)], for: "a")
        disk.finishWriting()
        let ready = await cache().prepared("a")
        #expect(ready.segments?.isStale == true && ready.segments?.value.first?.end == 2)
        #expect(ready.player == nil)
    }

    @Test func expiry() {
        #expect(VideoPreloadCache.Timed(1, for: 60).fresh == 1)
        #expect(VideoPreloadCache.Timed(1, for: -1).fresh == nil)
        #expect(VideoPreloadCache.Timed(1, for: -1).saved.value == 1)
    }

    @Test func forgetsLeastRecentlyUsed() async {
        let cache = cache()
        for number in 0..<VideoPreloadCache.capacity {
            await cache.save(tracking: Self.tracking, for: "\(number)", generation: nil)
        }
        _ = await cache.prepared("0")
        await cache.save(tracking: Self.tracking, for: "новый", generation: nil)
        #expect(await cache.prepared("0").tracking != nil)
        #expect(await cache.prepared("1").tracking == nil)
    }

    /// Чужие отметки и оценки после выхода из аккаунта остаться не должны.
    @Test func signOutForgetsAccount() async {
        let cache = cache()
        await cache.applyAuthSnapshot(signedIn(1))
        #expect(await cache.save(tracking: Self.tracking, next: Self.next, for: "a", generation: 1))
        await cache.applyAuthSnapshot(.signedOut(generation: 2))
        #expect(await cache.prepared("a").summary == "")
        #expect(await !cache.save(tracking: Self.tracking, for: "a", generation: 1))
        // Опоздавший прошлый вход не возвращается.
        await cache.applyAuthSnapshot(signedIn(1))
        #expect(await cache.generation == 2)
    }

    @Test func preparesInBackground() async throws {
        let body = try YouTubeReplay.fixture("plain-player-visionOS.json")
        let replay = YouTubeReplay { request in
            switch request.url?.lastPathComponent {
            case "player": .init(body: body)
            case "skipSegments": .init(body: Data(#"[{"segment":[1,2],"category":"sponsor"}]"#.utf8))
            default: .init(body: Data("{}".utf8))
            }
        }
        let cache = cache(replay)
        for list in ["WL", "LL", "PL123"] { await cache.prefetch(list, categories: [.sponsor]) }
        await cache.prefetch("a", categories: [.sponsor])
        for _ in 0..<200 {
            if await cache.prepared("a").segments != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let ready = await cache.prepared("a")
        #expect(ready.player != nil && ready.segments?.value.count == 1)
        #expect(await cache.pendingPlayer("a") == nil)
        #expect(await cache.running.isEmpty)
        #expect(!replay.requested.contains { $0.absoluteString.contains("PL123") })
    }

    /// Карточке хватает одного вопроса, а ролику, который точно будет следующим, готовится всё.
    @Test func cardCostsOneQuestion() async throws {
        let body = try YouTubeReplay.fixture("plain-player-visionOS.json")
        let replay = YouTubeReplay { $0.url?.lastPathComponent == "player" ? .init(body: body) : .init(body: Data("{}".utf8)) }
        let cache = cache(replay)
        func questions(_ id: String, _ priority: PrefetchPriority) async throws -> Int {
            let before = replay.requested.filter { $0.path().contains("youtubei") }.count
            await cache.prefetch(id, categories: [], priority: priority)
            for _ in 0..<200 {
                try await Task.sleep(for: .milliseconds(20))
                if await cache.running.isEmpty, await cache.waiting.isEmpty { break }
            }
            #expect(await cache.prepared(id).player != nil)
            return replay.requested.filter { $0.path().contains("youtubei") }.count - before
        }
        #expect(try await questions("a", .visible) == 1)
        #expect(try await questions("b", .nextInQueue) > 1)
    }

    /// Заподозрил робота — ни очередь, ни новые карточки его больше не спрашивают.
    @Test func refusalSilencesPreload() async throws {
        let replay = YouTubeReplay { _ in .init(status: 429) }
        let cache = cache(replay)
        for number in 0..<6 { await cache.prefetch("\(number)", categories: []) }
        for _ in 0..<200 {
            try await Task.sleep(for: .milliseconds(20))
            if await cache.running.isEmpty { break }
        }
        let asked = replay.requested.filter { $0.path().contains("youtubei") }.count
        #expect(asked >= 1 && asked <= 2)
        #expect(await cache.waiting.isEmpty)
        await cache.prefetch("новый", categories: [])
        #expect(await cache.running.isEmpty)
        #expect(await cache.waiting.isEmpty)
    }

    @Test func offlineQueueKeepsOrder() async {
        let cache = cache()
        await cache.connectionChanged(.none)
        await cache.prefetch("сосед", categories: [], priority: .neighbour)
        await cache.prefetch("экран", categories: [])
        await cache.prefetch("следующий", categories: [], priority: .nextInQueue)
        await cache.prefetch("сосед", categories: [], priority: .nextInQueue)
        let order = await cache.waiting.map(\.id)
        // Сетевой монитор мог успеть ожить; тогда очередь уже разобрана.
        if order.count == 3 { #expect(order == ["следующий", "сосед", "экран"]) }
        for number in 0..<40 { await cache.prefetch("\(number)", categories: []) }
        #expect(await cache.waiting.count <= VideoPreloadCache.queueLimit)
    }

    @Test func metersConnection() {
        #expect([VideoPreloadCache.Connection.none, .metered, .fast].map(\.workers) == [0, 1, 2])
    }
}

@Suite("Сведения о роликах на диске") struct DiskCacheTests {
    private let folder = URL.temporaryDirectory.appending(path: "disk-\(UUID().uuidString)")

    @Test func roundTrip() {
        let cache = VideoDiskCache(folder: folder)
        #expect(cache.load([Int].self, "a", .next) == nil)
        cache.save([1, 2], "a", .next)
        cache.finishWriting()
        #expect(cache.load([Int].self, "a", .next) == [1, 2])
        #expect(cache.load([Int].self, "a", .endCards) == nil)
        cache.removeAll()
        #expect(cache.load([Int].self, "a", .next) == nil)
    }

    @Test(arguments: ["../../etc/passwd", "a/b", ".."])
    func nameStaysInFolder(id: String) {
        let cache = VideoDiskCache(folder: folder)
        #expect(cache.file(id, .next).deletingLastPathComponent().path() == folder.appending(path: "").path())
    }

    @Test func oldFilesGoFirst() throws {
        let cache = VideoDiskCache(folder: folder, limit: 1_000)
        let text = String(repeating: "x", count: 400)
        for (age, id) in ["старый", "средний"].enumerated() {
            cache.save(text, id, .next)
            cache.finishWriting()
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(age - 10) * 60)],
                                                  ofItemAtPath: cache.file(id, .next).path(percentEncoded: false))
        }
        cache.save(text, "новый", .next)
        cache.finishWriting()
        #expect(cache.load(String.self, "старый", .next) == nil)
        #expect(cache.load(String.self, "средний", .next) != nil && cache.load(String.self, "новый", .next) != nil)
    }
}
