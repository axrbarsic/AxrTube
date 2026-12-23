import Foundation
import os
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Выбор источника без плеера")
struct SourceResolverTests {
    /// Что отвечает CDN: статусы для плейлистов, сегментов, файлов и 360p.
    struct CDN: Sendable {
        var master = 200, playlists = 200, segments = 200, fileHead = 200, fileMiddle = 200, muxed = 200
        var offline = false
    }

    final class Calls: Sendable {
        private let list = OSAllocatedUnfairLock(initialState: [StreamClient]())
        func add(_ client: StreamClient) { list.withLock { $0.append(client) } }
        var all: [StreamClient] { list.withLock { $0 } }
    }

    private let calls = Calls()

    private func replay(_ cdn: CDN) -> YouTubeReplay {
        YouTubeReplay { request in
            guard !cdn.offline, let url = request.url else { return nil }
            func file(_ name: String, _ status: Int) -> YouTubeReplay.Reply {
                .init(status: status, body: status == 200 ? (try? YouTubeReplay.fixture(name)) ?? Data() : Data())
            }
            if url.path.hasSuffix("master.m3u8") { return file("plain-master.m3u8", cdn.master) }
            if url.pathExtension == "m3u8" {
                return file(url.lastPathComponent.hasPrefix("233") ? "plain-233-0.m3u8" : "plain-229-0.m3u8", cdn.playlists)
            }
            if url.pathExtension == "ts" { return .init(status: cdn.segments) }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let range = query.first(where: { $0.name == "range" })?.value else { return .init(status: cdn.muxed) }
            guard range.hasPrefix("0-") else { return .init(status: cdn.fileMiddle) }
            let audio = query.first { $0.name == "mime" }?.value?.hasPrefix("audio") == true
            return file(audio ? "plain-audio-head.bin" : "plain-video-head.bin", cdn.fileHead)
        }
    }

    /// Записанные ответы клиентов; остальные клиенты отказывают.
    private func resolver(_ replay: YouTubeReplay, startup: String? = "visionOS", others: [StreamClient: String] = [:],
                          errors: [StreamClient: APIError] = [:]) -> SourceResolver {
        let calls = calls
        return SourceResolver(session: replay.session) { client, _ in
            defer { withExtendedLifetime(replay) {} }
            calls.add(client)
            if let error = errors[client] { throw error }
            guard let name = client == .startup ? startup : others[client] else {
                throw APIError.unavailable("нет записи")
            }
            return try await YouTubeReplay.playerInfo(client: name)
        }
    }

    private func request(_ change: (inout SourceResolver.Request) -> Void = { _ in }) -> SourceResolver.Request {
        var request = SourceResolver.Request(video: "plain")
        change(&request)
        return request
    }

    @Test func workingHLSIsChosenAndChecked() async throws {
        let replay = replay(CDN())
        let stream = try await resolver(replay).resolve(request())
        #expect(stream.key == .init(client: .startup, kind: .hls))
        #expect(calls.all == [.startup])
        #expect(replay.requested.filter { $0.pathExtension == "ts" }.count == 2)
    }

    @Test func firstStartSpendsNoExtraRequests() async throws {
        let replay = replay(CDN())
        let known = try await YouTubeReplay.playerInfo(client: "visionOS")
        let stream = try await resolver(replay).resolve(request { $0.trustsFirstHLS = true; $0.known = known })
        #expect(stream.kind == .hls && calls.all.isEmpty && replay.requested.isEmpty)
    }

    /// Свежие ролики: мастер есть, а на дорожки YouTube отвечает 404.
    @Test func missingPlaylistsFallBackToFilesOfTheSameAnswer() async throws {
        let stream = try await resolver(replay(CDN(playlists: 404))).resolve(request())
        #expect(stream.key == .init(client: .startup, kind: .files))
        #expect(stream.fileMaster != nil && calls.all == [.startup])
    }

    @Test func rejectedSegmentsCloseHLS() async throws {
        let stream = try await resolver(replay(CDN(segments: 403))).resolve(request())
        #expect(stream.kind == .files)
    }

    /// Начало файла отдаётся, середина отклонена: такой файл оборвётся при игре.
    @Test func fileWithRejectedMiddleIsNotUsed() async throws {
        let replay = replay(CDN(playlists: 404, fileMiddle: 403))
        let stream = try await resolver(replay, others: [.mobileWeb: "MWEB"]).resolve(request())
        #expect(stream.key == .init(client: .mobileWeb, kind: .muxed))
    }

    @Test func nothingWorksEndsWithError() async throws {
        let replay = replay(CDN(playlists: 404, fileMiddle: 403, muxed: 403))
        let resolver = resolver(replay, others: [.mobileWeb: "MWEB", .androidVR: "iOS"])
        await #expect(throws: APIError.self) { try await resolver.resolve(request()) }
        #expect(Set(calls.all) == [.startup, .androidVR, .mobileWeb, .webSafari, .android, .tvEmbedded])
    }

    @Test func failedSourceIsNotOfferedAgain() async throws {
        let stream = try await resolver(replay(CDN())).resolve(request { $0.excluded = [.init(client: .startup, kind: .hls)] })
        #expect(stream.kind == .files)
    }

    /// Сохранённый ответ без рабочих адресов не должен закрывать путь к новому.
    @Test func staleAnswerIsRequestedAgain() async throws {
        let known = try await YouTubeReplay.playerInfo(client: "MWEB")
        let stream = try await resolver(replay(CDN(muxed: 403))).resolve(request { $0.known = known })
        #expect(stream.key == .init(client: .startup, kind: .hls) && calls.all == [.startup])
    }

    @Test func airPlayGetsOnlyRemoteAddresses() async throws {
        let replay = replay(CDN(playlists: 404))
        let stream = try await resolver(replay, others: [.mobileWeb: "MWEB"]).resolve(request { $0.remotePlayback = true })
        #expect(stream.kind == .muxed && stream.url.host != "127.0.0.1")
    }

    /// AndroidVR просит «доказать, что вы не бот» и на свободной сети.
    @Test func botCheckOfSpareClientDoesNotStopSearch() async throws {
        let resolver = resolver(replay(CDN()), startup: "MWEB", others: [.webSafari: "visionOS"],
                                errors: [.androidVR: .ipBlocked("not a bot")])
        #expect(try await resolver.resolve(request()).key == .init(client: .webSafari, kind: .hls))
    }

    @Test func blockedNetworkStopsAtOnce() async throws {
        let resolver = resolver(replay(CDN()), errors: [.startup: .ipBlocked("not a bot")])
        await #expect(throws: APIError.self) { try await resolver.resolve(request { $0.isSignedIn = true }) }
        #expect(calls.all == [.startup])
    }

    @Test func closedVideoAsksAccountOnlyWhenSignedIn() async throws {
        let errors: [StreamClient: APIError] = [.startup: .signInRequired]
        let resolver = resolver(replay(CDN()), others: [.tvAccount: "visionOS"], errors: errors)
        await #expect(throws: APIError.self) { try await resolver.resolve(request()) }
        #expect(calls.all == [.startup])
        #expect(try await resolver.resolve(request { $0.isSignedIn = true }).key.client == .tvAccount)
    }

    @Test func lostNetworkIsReportedAsNetworkProblem() async throws {
        let resolver = resolver(replay(CDN(offline: true)), errors: [:])
        let known = try await YouTubeReplay.playerInfo(client: "visionOS")
        await #expect(throws: (any Error).self) { try await resolver.resolve(request { $0.known = known }) }
    }

    @Test func attemptsCloseSourceAfterSecondFailure() {
        let key = ResolvedStream.Key(client: .startup, kind: .hls)
        var attempts = StreamAttempts()
        attempts.failed(key, playedFor: 0)
        #expect(attempts.excluded().isEmpty)
        attempts.failed(key, playedFor: 120)
        #expect(attempts.excluded().isEmpty)
        attempts.failed(key, playedFor: 0)
        #expect(attempts.excluded() == [key])
    }
}
