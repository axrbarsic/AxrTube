import Foundation
import os
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Воспроизводит записанные ответы YouTube. Каждый экземпляр изолирован
/// заголовком, поэтому тесты можно запускать параллельно.
final class YouTubeReplay: Sendable {
    struct Reply: Sendable { var status = 200; var body = Data() }
    typealias Handler = @Sendable (URLRequest) -> Reply?

    static let header = "X-Replay-ID"
    private let id = UUID().uuidString
    private static let handlers = OSAllocatedUnfairLock(initialState: [String: Handler]())
    private static let requests = OSAllocatedUnfairLock(initialState: [String: [URL]]())

    init(_ handler: @escaping Handler) {
        let id = self.id
        Self.handlers.withLock { $0[id] = handler }
    }

    deinit {
        let id = self.id
        Self.handlers.withLock { $0[id] = nil }
        Self.requests.withLock { $0[id] = nil }
    }

    var session: TrafficSession { session(policy: .normal) }

    var configuration: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ReplayProtocol.self]
        config.httpAdditionalHeaders = [Self.header: id]
        return config
    }

    func session(policy: PlaybackPolicy) -> TrafficSession {
        TrafficSession(configuration: configuration, policy: { policy })
    }

    var requested: [URL] { Self.requests.withLock { $0[id] ?? [] } }

    static func fixture(_ name: String) throws -> Data {
        guard let folder = Bundle.module.url(forResource: "YouTube", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: folder.appendingPathComponent(name))
    }

    /// Ответ `/player`, записанный для клиента, разобранный кодом приложения.
    static func playerInfo(_ video: String = "plain", client: String) async throws -> PlayerInfo {
        let body = try fixture("\(video)-player-\(client).json")
        let replay = YouTubeReplay { _ in Reply(body: body) }
        let info = try await InnerTubeAPI(authToken: nil, session: replay.session).fetchPlayerInfo(videoId: video)
        withExtendedLifetime(replay) {}
        return info
    }

    fileprivate static func reply(to request: URLRequest) -> Reply? {
        guard let id = request.value(forHTTPHeaderField: header), let url = request.url else { return nil }
        requests.withLock { $0[id, default: []].append(url) }
        return handlers.withLock { $0[id] }?(request)
    }
}

private final class ReplayProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let reply = YouTubeReplay.reply(to: request),
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}
