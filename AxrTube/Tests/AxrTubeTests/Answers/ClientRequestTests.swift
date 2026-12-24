import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

@Suite("Запросы к YouTube") struct ClientRequestTests {
    /// Сервер, который отвечает по последней части адреса и запоминает запросы.
    private final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [URLRequest] = []
        private(set) var replay: YouTubeReplay!

        init(_ answers: [String: String]) {
            replay = YouTubeReplay { [unowned self] request in
                lock.withLock { seen.append(request) }
                let answer = answers.first { request.url?.path().hasSuffix($0.key) == true }?.value
                return .init(body: Data((answer ?? "{}").utf8))
            }
        }

        func requests(_ end: String) -> [URLRequest] {
            lock.withLock { seen.filter { $0.url?.path().hasSuffix(end) == true } }
        }
    }

    // MARK: Канал по имени «@…»

    private static let id = "UCWZDfaQEe-JT-3SKPHLnX5Q"
    private static let page = #"{"metadata":{"channelMetadataRenderer":{"externalId":"\#(id)"}},"header":{"c4TabbedHeaderRenderer":{"title":"Канал"}}}"#

    @Test(arguments: [
        #"{"endpoint":{"browseEndpoint":{"browseId":"\#(id)"}}}"#,
        #"{"error":{"code":400}}"#,
        #"{"endpoint":{"urlEndpoint":{"url":"https://www.youtube.com/Kanal"}}}"#,
    ])
    func handleBecomesChannel(answer: String) async throws {
        let search = #"""
        {"channelRenderer":{"channelId":"\#(Self.id)","longBylineText":{"runs":[{"navigationEndpoint":{"browseEndpoint":{"canonicalBaseUrl":"/@Kanal"}}}]}}}
        """#
        let server = Server(["resolve_url": answer, "browse": Self.page, "search": search])
        let channel = try await InnerTubeAPI(authToken: nil, session: server.replay.session).channel("@kanal").channel
        #expect(channel.id == Self.id && channel.title == "Канал")
        #expect(server.requests("search").isEmpty == answer.contains("browseEndpoint"))
    }

    /// Лента телевизора знает канал только по имени «@…»; без ответа на него искать ради картинки не идём.
    @Test func avatarIsFoundByHandle() async throws {
        let picture = #"{"metadata":{"channelMetadataRenderer":{"avatar":{"thumbnails":[{"url":"https://yt3.ggpht.com/a=s900-c"}]}}}}"#
        let known = Server(["resolve_url": #"{"endpoint":{"browseEndpoint":{"browseId":"\#(Self.id)"}}}"#, "browse": picture])
        let found = try await InnerTubeAPI(authToken: nil, session: known.replay.session).channelAvatar("@kanal")
        #expect(found?.absoluteString == "https://yt3.ggpht.com/a=s176-c")

        let unknown = Server(["resolve_url": "{}", "browse": picture, "search": "{}"])
        #expect(try await InnerTubeAPI(authToken: nil, session: unknown.replay.session).channelAvatar("@kanal") == nil)
        #expect(unknown.requests("search").isEmpty)
    }

    @Test func knownChannelIsNotLookedUp() async throws {
        let server = Server(["browse": Self.page])
        _ = try await InnerTubeAPI(authToken: nil, session: server.replay.session).channel(Self.id)
        #expect(server.requests("resolve_url").isEmpty)
    }

    // MARK: Отметки просмотра

    private static let tracking = #"""
    {"playabilityStatus":{"status":"OK"},"playbackTracking":{
     "videostatsPlaybackUrl":{"baseUrl":"https://www.youtube.com/api/stats/playback?c=TVHTML5"},
     "videostatsWatchtimeUrl":{"baseUrl":"https://www.youtube.com/api/stats/watchtime?c=TVHTML5"}}}
    """#

    @Test func trackingAddressesComeFromSite() async throws {
        let server = Server(["player": Self.tracking])
        let api = InnerTubeAPI(authToken: "token", session: server.replay.session)
        await api.setSAPISID("cookie")
        let found = await api.fetchAuthenticatedTrackingURLs(videoId: "abc")
        #expect(found?.playbackURL.path() == "/api/stats/playback" && found?.watchtimeURL.path() == "/api/stats/watchtime")
        let request = try #require(server.requests("player").first)
        #expect(request.url?.host() == "www.youtube.com")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("SAPISIDHASH ") == true)
    }

    @Test func guestHasNoTracking() async {
        let server = Server([:])
        #expect(await InnerTubeAPI(authToken: nil, session: server.replay.session).fetchAuthenticatedTrackingURLs(videoId: "abc") == nil)
        #expect(server.requests("player").isEmpty)
    }

    @Test(arguments: ["playback", "watchtime"])
    func ownReportAddressNamesClient(kind: String) {
        let items = URLComponents(url: InnerTubeAPI.reportURL(kind, "abc"), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "c", value: "TVHTML5")) && items.contains(URLQueryItem(name: "docid", value: "abc")))
    }

    // MARK: Рекламные вставки

    @Test func segments() async throws {
        let answer = #"[{"segment":[1.5,20],"category":"sponsor"},{"segment":[3],"category":"intro"},{"segment":[1,2],"category":"новая"}]"#
        let server = Server(["skipSegments": answer])
        let service = SponsorBlockService(session: server.replay.session)
        let found = try #require(await service.fetchSegments(videoId: "abc", categories: [.sponsor, .intro]))
        #expect(found.map(\.start) == [1.5] && found.map(\.end) == [20] && found.map(\.category) == [.sponsor])
        #expect(await service.fetchSegments(videoId: "abc", categories: [])?.isEmpty == true)
        #expect(server.requests("skipSegments").count == 1)
    }

    /// «Вставок нет» запоминается на два часа, поэтому сбой должен от него отличаться.
    @Test(arguments: [(404, true), (429, false), (500, false)])
    func segmentFailureIsNotEmptyAnswer(status: Int, isAnswer: Bool) async {
        let replay = YouTubeReplay { _ in .init(status: status, body: Data("Not Found".utf8)) }
        let found = await SponsorBlockService(session: replay.session).fetchSegments(videoId: "abc", categories: [.sponsor])
        #expect((found != nil) == isAnswer)
    }

    // MARK: Повтор при сбоях

    @Test(arguments: [
        (URLError(.timedOut) as any Error, 3), (URLError(.networkConnectionLost), 3), (APIError.httpError(503), 3),
        (URLError(.cancelled), 1), (APIError.httpError(404), 1), (CancellationError(), 1),
    ])
    func retriesOnlyTemporaryFailures(failure: any Error, expected: Int) async {
        var calls = 0
        await #expect(throws: (any Error).self) {
            try await retrying(attempts: 3, pause: 0.001) { calls += 1; throw failure }
        }
        #expect(calls == expected)
    }

    @Test func secondAttemptWins() async throws {
        var calls = 0
        let value = try await retrying(pause: 0.001) {
            calls += 1
            if calls == 1 { throw URLError(.timedOut) }
            return calls
        }
        #expect(value == 2)
    }
}
