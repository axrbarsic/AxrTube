import Foundation

/// Resolves a link without accessing the network for known YouTube formats.
/// For other web links, follows bounded redirects and scans a small HTML prefix.
public actor URLVideoResolver {
    public static let maxRedirects = 5
    public static let hopTimeout: TimeInterval = 5
    public static let totalTimeout: TimeInterval = 12
    public static let maxBodyBytes = 256 * 1024

    package struct Response: Sendable {
        let status: Int
        var location: String?
        var contentType: String?
        var body = Data()
    }

    package typealias Fetch = @Sendable (URLRequest) async throws -> Response?
    private let fetch: Fetch
    private let timeout: Duration

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = Self.hopTimeout
        configuration.timeoutIntervalForResource = Self.totalTimeout
        let session = TrafficSession(configuration: configuration, delegate: RedirectBlockingDelegate())

        timeout = .seconds(Self.totalTimeout)
        fetch = { request in
            let (bytes, urlResponse) = try await session.bytes(for: request, .link)
            defer { bytes.task.cancel() }
            guard let http = urlResponse as? HTTPURLResponse else { return nil }

            var response = Response(
                status: http.statusCode,
                location: http.value(forHTTPHeaderField: "Location"),
                contentType: http.value(forHTTPHeaderField: "Content-Type")
            )
            // Never download redirect bodies, binary files, or a complete large page.
            if request.httpMethod == "GET",
               (200..<300).contains(response.status),
               Self.isHTML(response.contentType) {
                for try await byte in bytes {
                    try Task.checkCancellation()
                    response.body.append(byte)
                    if response.body.count == Self.maxBodyBytes { break }
                }
            }
            return response
        }
    }

    package init(timeout: Duration = .seconds(12), fetch: @escaping Fetch) {
        self.timeout = timeout
        self.fetch = fetch
    }

    public func resolve(url: URL, onProgress: (@Sendable (String) -> Void)? = nil) async -> String? {
        guard !Task.isCancelled else { return nil }
        if let id = Self.directID(from: url) { return id }
        guard Self.isWebDestination(url) else { return nil }

        return await withTaskGroup(of: String?.self) { group in
            group.addTask { await self.resolveWebURL(url, onProgress: onProgress) }
            group.addTask { [timeout] in
                try? await Task.sleep(for: timeout)
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    private func resolveWebURL(_ startURL: URL, onProgress: (@Sendable (String) -> Void)?) async -> String? {
        var current = startURL
        var remainingHops = Self.maxRedirects
        onProgress?("Following redirect links…")

        // Many servers return a different result to HEAD (or reject it). Keep
        // the terminal URL, then give GET a chance to follow any remaining hops.
        while !Task.isCancelled {
            guard let response = await request(current, method: "HEAD"),
                  Self.isRedirect(response.status), let location = response.location
            else { break }
            guard let next = URL(string: location, relativeTo: current)?.absoluteURL
            else { return nil }
            guard remainingHops > 0 else { return nil }
            if let id = Self.directID(from: next) { return id }
            guard next != current, Self.isWebDestination(next) else { return nil }
            remainingHops -= 1
            current = next
        }

        onProgress?("Scanning page for video links…")
        while !Task.isCancelled {
            guard let response = await request(current, method: "GET") else { return nil }
            if Self.isRedirect(response.status), let location = response.location {
                guard remainingHops > 0, let next = URL(string: location, relativeTo: current)?.absoluteURL
                else { return nil }
                if let id = Self.directID(from: next) { return id }
                guard next != current, Self.isWebDestination(next) else { return nil }
                remainingHops -= 1
                current = next
                continue
            }
            guard (200..<300).contains(response.status), Self.isHTML(response.contentType) else { return nil }
            let prefix = response.body.prefix(Self.maxBodyBytes)
            guard let html = String(data: prefix, encoding: .utf8)
                      ?? String(data: prefix, encoding: .isoLatin1),
                  let found = PageLinkFinder.videoURL(in: html)
            else { return nil }
            return Self.directID(from: found)
        }
        return nil
    }

    private func request(_ url: URL, method: String) async -> Response? {
        guard !Task.isCancelled else { return nil }
        var request = URLRequest(url: url, timeoutInterval: Self.hopTimeout)
        request.httpMethod = method
        request.setValue("AxrTube/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html, application/xhtml+xml", forHTTPHeaderField: "Accept")
        return try? await fetch(request)
    }

    private static func directID(from url: URL) -> String? {
        guard url.user == nil, url.password == nil, url.port == nil,
              let id = YouTubeLinkHandler.videoID(from: url),
              ShareIntentInbox.isValidVideoID(id)
        else { return nil }
        return id
    }

    private static func isRedirect(_ status: Int) -> Bool {
        [301, 302, 303, 307, 308].contains(status)
    }

    private static func isHTML(_ contentType: String?) -> Bool {
        guard let mime = contentType?.split(separator: ";", maxSplits: 1).first?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        else { return false }
        return mime == "text/html" || mime == "application/xhtml+xml"
    }

    private static func isWebDestination(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil,
              url.port == nil || url.port == (scheme == "https" ? 443 : 80),
              let rawHost = url.host?.lowercased()
        else { return false }
        let host = rawHost.hasSuffix(".") ? String(rawHost.dropLast()) : rawHost
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        // Do not send input URLs with numeric, local or single-label destinations
        // through the app's network client. This isn't a DNS or VPN trust check.
        guard labels.count >= 2, !labels.contains(where: { $0.isEmpty }),
              !host.contains(":"), !["localhost", "local", "internal", "lan", "home", "arpa"].contains(labels.last),
              !labels.allSatisfy({ label in
                  label.utf8.allSatisfy { (48...57).contains($0) } ||
                      (label.hasPrefix("0x") && label.dropFirst(2).allSatisfy(\.isHexDigit))
              })
        else { return false }
        return true
    }
}

private final class RedirectBlockingDelegate: TrafficMeterDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
