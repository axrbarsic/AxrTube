import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

extension RussianTranscriptTests {
    @Test("Word-timed transcript invalidates the old cache identity")
    func wordTimedCacheMigration() {
        let legacy = [CaptionCue(startTime: 0, endTime: 4, text: "English phrase")]
        let wordTimed = [CaptionCue(
            startTime: 0,
            endTime: 4,
            text: "English phrase",
            activationTime: 3.6
        )]

        #expect(RussianTranscriptPolicy.cacheSchemaVersion == 3)
        #expect(RussianTranscriptPolicy.sourceHash(cues: legacy)
            != RussianTranscriptPolicy.sourceHash(cues: wordTimed))
    }

    @Test("Completed Russian cache reopens without another inference")
    func cacheRoundTrip() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("axrtube-russian-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = cues(language: "en")
        let request = RussianTranscriptRequest(
            videoID: "cache-video",
            sourceTrackID: "english-manual",
            sourceCues: source,
            sourceLanguageCode: "en",
            sourceHash: RussianTranscriptPolicy.sourceHash(cues: source),
            playbackTime: 0
        )
        let cache = RussianTranscriptCache(baseDirectory: directory)
        let translations = Dictionary(uniqueKeysWithValues: source.indices.map {
            ($0, "Русская кэшированная реплика \($0)")
        })
        try await cache.store(
            request: request,
            translationsByIndex: translations,
            completed: true,
            resumeCount: 0
        )
        let loaded = await cache.load(request: request)
        #expect(loaded?.completed == true)
        #expect(loaded?.translationsByIndex.count == source.count)
    }

    @Test("Streaming out-of-order responses map only through stable client identifiers")
    func streamingIdentifiers() {
        let videoID = "stream-video"
        let trackID = "track-en"
        let hash = "abc"
        let identifiers = Dictionary(uniqueKeysWithValues: [2, 5, 9].map { index in
            (RussianTranscriptPolicy.stableClientIdentifier(
                videoID: videoID,
                sourceTrackID: trackID,
                sourceHash: hash,
                cueIndex: index
            ), index)
        })
        let outOfOrder = [9, 2, 5].map {
            RussianTranscriptPolicy.stableClientIdentifier(
                videoID: videoID,
                sourceTrackID: trackID,
                sourceHash: hash,
                cueIndex: $0
            )
        }
        #expect(outOfOrder.compactMap {
            RussianTranscriptPolicy.responseIndex(
                clientIdentifier: $0,
                expectedIdentifiers: identifiers
            )
        } == [9, 2, 5])
        #expect(RussianTranscriptPolicy.responseIndex(
            clientIdentifier: "stale-request",
            expectedIdentifiers: identifiers
        ) == nil)
    }

    @Test("Atomic partial cache resumes after simulated suspension without repeating completed cues")
    func partialCacheResume() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("axrtube-russian-partial-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = cues(language: "en", count: 40)
        let request = RussianTranscriptRequest(
            videoID: "background-video",
            sourceTrackID: "track-en",
            sourceCues: source,
            sourceLanguageCode: "en",
            sourceHash: RussianTranscriptPolicy.sourceHash(cues: source),
            playbackTime: 60
        )
        let cache = RussianTranscriptCache(baseDirectory: directory)
        let completed = Dictionary(uniqueKeysWithValues: (0..<13).map {
            ($0, "Русская реплика \($0)")
        })
        try await cache.store(
            request: request,
            translationsByIndex: completed,
            completed: false,
            resumeCount: 1
        )

        let loaded = try #require(await cache.load(request: request))
        var resumed = RussianTranscriptWorkQueue(
            cues: source,
            completedIndices: Set(loaded.translationsByIndex.keys),
            playbackTime: 60
        )
        let next = resumed.nextBatch()
        #expect(next.allSatisfy { $0 >= 13 })
        #expect(loaded.resumeCount == 1)
    }

    @Test("Cache identity separates exact caption tracks")
    func cacheSeparatesTracks() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("axrtube-russian-tracks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = cues(language: "en")
        let hash = RussianTranscriptPolicy.sourceHash(cues: source)
        let first = RussianTranscriptRequest(
            videoID: "same-video",
            sourceTrackID: "manual-en",
            sourceCues: source,
            sourceLanguageCode: "en",
            sourceHash: hash,
            playbackTime: 0
        )
        let second = RussianTranscriptRequest(
            videoID: "same-video",
            sourceTrackID: "auto-en",
            sourceCues: source,
            sourceLanguageCode: "en",
            sourceHash: hash,
            playbackTime: 0
        )
        let cache = RussianTranscriptCache(baseDirectory: directory)
        try await cache.store(
            request: first,
            translationsByIndex: [0: "Перевод"],
            completed: false,
            resumeCount: 0
        )
        #expect(await cache.load(request: first) != nil)
        #expect(await cache.load(request: second) == nil)
    }
}
