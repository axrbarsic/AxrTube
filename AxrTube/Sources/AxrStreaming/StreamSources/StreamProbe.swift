import Foundation

/// Проверяет источник маленькими запросами, без AVPlayer: плейлисты
/// открываются, а сегменты и середина файла действительно отдаются.
struct StreamProbe: Sendable {
    enum Verdict: Equatable, Sendable {
        case playable
        /// YouTube ответил отказом.
        case rejected(Int)
        /// Ответ получен, но играть в нём нечего.
        case unusable
        /// Сеть не дала ответа: об источнике ничего не известно.
        case unreachable
    }

    private enum Failure: Error { case verdict(Verdict) }

    package let session: TrafficSession
    package var timeout: TimeInterval = 8

    package func check(_ stream: ResolvedStream) async -> Verdict {
        do {
            switch stream.kind {
            case .hls: try await checkHLS(stream)
            case .files: try await checkFiles(stream)
            case .muxed: try await status(stream.url, stream.headers)
            }
            return .playable
        } catch Failure.verdict(let verdict) {
            return verdict
        } catch {
            return .unreachable
        }
    }

    private func checkHLS(_ stream: ResolvedStream) async throws {
        let master = try await text(stream.url, stream.headers)
        guard HLSPlaylistText.isMaster(master) else {
            // Часть трансляций отдаёт сразу плейлист дорожки.
            try await checkPlaylist(master, base: stream.url, stream.headers)
            return
        }
        let variants = HLSPlaylistText.variants(in: master, base: stream.url)
        guard let variant = HLSPlaylistText.selectVariant(variants, maxHeight: 360, bandwidthBudget: nil) else {
            throw Failure.verdict(.unusable)
        }
        let audio = HLSCachingProxy.audioRendition(in: master, base: stream.url, group: variant.audioGroup)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for url in [variant.uri, audio].compactMap({ $0 }) {
                group.addTask { try await checkPlaylist(text(url, stream.headers), base: url, stream.headers) }
            }
            try await group.waitForAll()
        }
    }

    private func checkPlaylist(_ text: String, base: URL, _ headers: [String: String]) async throws {
        guard let segment = HLSPlaylistText.mediaPlaylist(text, base: base).segments.last else {
            throw Failure.verdict(.unusable)
        }
        try await status(segment, headers)
    }

    /// YouTube часто отдаёт начало файла и отклоняет середину, поэтому
    /// проверяется сегмент из середины звука и самого лёгкого видео.
    private func checkFiles(_ stream: ResolvedStream) async throws {
        guard let master = stream.fileMaster else { throw Failure.verdict(.unusable) }
        let video = HLSPlaylistText.variants(in: master, base: stream.url).min { $0.height < $1.height }?.uri
        try await withThrowingTaskGroup(of: Void.self) { group in
            for file in [stream.url, video].compactMap({ $0 }) {
                group.addTask {
                    var length = DirectFileHLS.firstRead
                    for _ in 0..<4 {
                        let head = try await data(DirectFileHLS.url(file, range: 0...(length - 1)), stream.headers)
                        switch DirectFileHLS.parse(head) {
                        case .index(let index):
                            let middle = index.segments[index.segments.count / 2].range
                            try await status(DirectFileHLS.url(file, range: middle), stream.headers)
                            return
                        case .needs(let more) where more > length: length = more
                        default: throw Failure.verdict(.unusable)
                        }
                    }
                    throw Failure.verdict(.unusable)
                }
            }
            try await group.waitForAll()
        }
    }

    // MARK: Запросы

    private func request(_ url: URL, _ headers: [String: String]) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    private func accept(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 || code == 206 else { throw Failure.verdict(code >= 500 ? .unreachable : .rejected(code)) }
    }

    private func data(_ url: URL, _ headers: [String: String]) async throws -> Data {
        let (data, response) = try await session.data(for: request(url, headers), .streamAddress)
        try accept(response)
        return data
    }

    private func text(_ url: URL, _ headers: [String: String]) async throws -> String {
        String(decoding: try await data(url, headers), as: UTF8.self)
    }

    /// Нужен только ответ сервера: тело обрывается сразу после заголовков.
    private func status(_ url: URL, _ headers: [String: String]) async throws {
        let (bytes, response) = try await session.bytes(for: request(url, headers), .streamAddress)
        bytes.task.cancel()
        try accept(response)
    }
}
