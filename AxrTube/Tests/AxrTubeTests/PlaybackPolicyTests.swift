import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Доказательство боевого режима: наружу уходит только разрешённое.
/// Проверяются запросы, дошедшие до сети, а не флаги.
@Suite("PlaybackPolicy")
struct PlaybackPolicyTests {
    private static let allowed: Set<TrafficPurpose> = [
        .account, .streamAddress, .audio, .segments,
        .catalog, .recommendations, .comments, .transcript, .summary, .action, .link, .watchHistory, .requestedAudio, .thumbnail,
    ]

    private func replay(_ body: String = "{}") -> YouTubeReplay {
        YouTubeReplay { _ in .init(body: Data(body.utf8)) }
    }

    @Test(arguments: TrafficPurpose.allCases)
    func onlyAllowedPurposesReachTheNetwork(_ purpose: TrafficPurpose) async throws {
        let replay = replay()
        let url = URL(string: "https://example.org/\(purpose.rawValue)")!
        _ = try await replay.session(policy: .normal).data(from: url, purpose)
        #expect(replay.requested.count == 1)

        let combat = replay.session(policy: .combat)
        if Self.allowed.contains(purpose) {
            _ = try await combat.data(from: url, purpose)
            #expect(replay.requested.count == 2)
        } else {
            let blocked = TrafficBlocked(purpose: purpose)
            await #expect(throws: blocked) { try await combat.data(from: url, purpose) }
            await #expect(throws: blocked) { try await combat.bytes(for: URLRequest(url: url), purpose) }
            await #expect(throws: blocked) { try await combat.download(from: url, purpose) }
            #expect(replay.requested.count == 1)
        }
    }

    /// Предзагрузка зовёт те же методы API, что и экран, но разрешается отдельно.
    @Test func backgroundWorkCannotBorrowAnAllowedPurpose() async throws {
        let replay = replay()
        let api = InnerTubeAPI(authToken: nil, session: replay.session(policy: .combat))
        await TrafficSession.$scope.withValue(.preload) {
            await #expect(throws: TrafficBlocked(purpose: .preload)) { try await api.fetchPlayerInfo(videoId: "plain") }
        }
        #expect(replay.requested.isEmpty)
    }

    @Test func dateLookupsStayOfflineAndAvatarsAskOneField() async throws {
        let replay = replay()
        let api = InnerTubeAPI(authToken: nil, session: replay.session(policy: .combat))
        _ = try? await api.publicationDate(of: "plain")
        #expect(replay.requested.isEmpty)
        _ = try? await api.channelAvatar("UC1")
        #expect(replay.requested.last?.query()?.contains("fields=metadata/channelMetadataRenderer/avatar") == true)
        _ = try? await api.search("музыка", after: nil, filter: SearchFilter())
        #expect(replay.requested.count == 2)
    }

    /// Настоящий ответ YouTube: от выбора ролика до списка дорожек.
    @Test func startingAVideoAsksOnlyForItsAddress() async throws {
        let player = try YouTubeReplay.fixture("dubbed-player-visionOS.json")
        let master = try YouTubeReplay.fixture("dubbed-master.m3u8")
        let replay = YouTubeReplay { request in
            guard let url = request.url else { return nil }
            if url.path.hasSuffix("/player") { return .init(body: player) }
            return url.pathExtension == "m3u8" ? .init(body: master) : nil
        }
        let session = replay.session(policy: .combat)
        let found = try await CombatResolution.resolve(
            api: InnerTubeAPI(authToken: nil, session: session), videoID: "dubbed", preferred: nil, session: session
        )
        #expect(!found.tracks.isEmpty)
        let extra = replay.requested.filter { !$0.path.hasSuffix("/player") && $0.pathExtension != "m3u8" }
        #expect(extra.isEmpty)
    }

    /// Режим включили посреди обычного просмотра: картинка перестаёт качаться
    /// сразу, даже если старая сессия кэша ещё жива.
    @Test func runningVideoSessionLosesVideoButNotAudio() async throws {
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="ru",DEFAULT=YES,URI="https://example.org/audio.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=500000,CODECS="avc1.4d401e,mp4a.40.2",RESOLUTION=640x360,AUDIO="a"
        https://example.org/video.m3u8
        """
        let replay = YouTubeReplay { request in
            guard let url = request.url else { return nil }
            let list = { (kind: String) in
                "#EXTM3U\n#EXT-X-TARGETDURATION:5\n#EXTINF:5.0,\nhttps://example.org/\(kind)-0.ts\n#EXT-X-ENDLIST\n"
            }
            switch url.lastPathComponent {
            case "master.m3u8": return .init(body: Data(master.utf8))
            case "audio.m3u8": return .init(body: Data(list("audio").utf8))
            case "video.m3u8": return .init(body: Data(list("video").utf8))
            default: return .init(body: Data(repeating: 1, count: 100))
            }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-policy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let proxy = HLSCachingProxy(cache: StreamSegmentCache(root: root), configuration: replay.configuration,
                                    estimateKey: "test.\(UUID().uuidString)", policy: { .combat })
        let entry = try #require(await proxy.startSession(
            videoID: "v\(UUID().uuidString.prefix(6))", masterURL: URL(string: "https://example.org/master.m3u8")!,
            headers: [:], preferredMaxHeight: 360
        ))
        func text(_ url: URL) async throws -> String {
            String(decoding: try await URLSession.shared.data(from: url).0, as: UTF8.self)
        }
        func paths(_ text: String, _ marker: String) -> [String] {
            text.split(whereSeparator: { "\n\"".contains($0) }).map(String.init).filter { $0.contains(marker) }
        }
        let lists = paths(try await text(entry), "/pl/")
        #expect(lists.count == 2)
        for list in lists {
            for segment in paths(try await text(URL(string: list, relativeTo: entry)!), "/seg/") {
                _ = try? await URLSession.shared.data(from: URL(string: segment, relativeTo: entry)!)
            }
        }
        await proxy.endSession()
        let media = Set(replay.requested.map(\.lastPathComponent).filter { $0.hasSuffix(".ts") })
        #expect(media == ["audio-0.ts"])
    }

    @Test func playerRulesFollowTheMode() {
        var settings = AppSettings()
        #expect(settings.policy == .normal && settings.policy.allowsVideo && !settings.policy.keepsSource)
        settings.combatMode = true
        #expect(!settings.policy.allowsVideo && settings.policy.keepsSource && settings.policy.defersExtras)
        #expect(settings.policy.startTimeout > PlaybackPolicy.normal.startTimeout)
    }
}
