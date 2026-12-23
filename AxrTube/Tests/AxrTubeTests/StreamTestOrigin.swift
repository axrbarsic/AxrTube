import Foundation
import os

/// A URLProtocol is instantiated by URLSession, not by its test. Route by an
/// unguessable per-test origin instead of keeping one process-wide "current"
/// fixture. Different suites may serve the same paths or go offline at once.
struct StreamTestOrigin: Sendable {
    private let domain = UUID().uuidString.lowercased() + ".invalid"
    var media: String { "https://m." + domain }
    var cdn: String { "https://cdn." + domain }

    var configuration: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StreamTestProtocol.self]
        return config
    }

    func serve(_ files: [String: Data]) {
        Self.fixtures.withLock { $0[domain] = files }
    }

    // Both intentionally offline and unknown URLs fail closed, without DNS.
    func goOffline() { close() }

    func close() {
        Self.fixtures.withLock { $0[domain] = nil }
    }

    private static let fixtures = OSAllocatedUnfairLock(initialState: [String: [String: Data]]())

    fileprivate static func response(for url: URL) -> Data? {
        guard let host = url.host,
              let dot = host.firstIndex(of: ".") else { return nil }
        let domain = String(host[host.index(after: dot)...])
        return fixtures.withLock { $0[domain]?[url.absoluteString] }
    }
}

private final class StreamTestProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let data = StreamTestOrigin.response(for: url),
              let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": url.pathExtension == "ts" ? "video/mp2t" : "application/vnd.apple.mpegurl"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
