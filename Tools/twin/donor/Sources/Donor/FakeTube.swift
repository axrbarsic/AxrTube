import Foundation

/// YouTube на столе: те же ответы, что в тестах Flutter, лежат в `contracts/tube.json`. В настоящую сеть стенд не ходит.
final class FakeTube: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answers: [String: Any] = [:]

    static func start(_ folder: URL) throws {
        answers = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "tube.json"))) as? [String: Any] ?? [:]
        URLProtocol.registerClass(self)
        // Сессии со своими настройками спрашивают список классов у настроек.
        let real = class_getInstanceMethod(object_getClass(URLSessionConfiguration.default), #selector(getter: URLSessionConfiguration.protocolClasses))
        let ours = class_getInstanceMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.onlyFake))
        if let real, let ours { method_exchangeImplementations(real, ours) }
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() != "127.0.0.1" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let (status, body) = answer(url)
        let head = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: head, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func answer(_ url: URL) -> (Int, Data) {
        let asked = sent.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        // Свой ответ на особый запрос: «адрес слова запроса».
        let special = (asked["query"] as? String).flatMap { Self.answers["\(url.path()) \($0)"] }
        if let known = special ?? Self.answers[url.path()], var data = try? JSONSerialization.data(withJSONObject: known) {
            if let id = asked["videoId"] as? String {
                data = Data(String(decoding: data, as: UTF8.self).replacing("$id", with: id).utf8)
            }
            return (200, data)
        }
        return switch url.path() {
        case "/videoplayback": (206, Self.sound(url, request.value(forHTTPHeaderField: "Range")))
        case "/captions": (200, Data(Self.captions.utf8))
        case "/complete/search": (200, Data(#"f(["дж",[["джаз"],["джазовая гитара"]]])"#.utf8))
        default: (206, Data())
        }
    }

    /// Звук для боевого режима: кусок просят параметром `range` или заголовком.
    private static func sound(_ url: URL, _ header: String?) -> Data {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["AXR_MEDIA"] ?? "media")
        guard let data = try? Data(contentsOf: folder.appending(path: "clip.m4a")) else { return Data() }
        let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "range" }?.value
            ?? header?.replacing("bytes=", with: "")
        let ends = asked?.split(separator: "-").compactMap { Int($0) } ?? []
        guard let first = ends.first, first < data.count else { return data }
        return data[first...min(ends.count > 1 ? ends[1] : .max, data.count - 1)]
    }

    /// Тело запроса внутри URLProtocol приходит потоком.
    private var sent: Data? {
        guard let stream = request.httpBodyStream else { return request.httpBody }
        stream.open()
        defer { stream.close() }
        var data = Data(), part = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&part, maxLength: part.count), count > 0 { data.append(contentsOf: part[..<count]) }
        return data
    }

    private static let captions = "WEBVTT\n\n" + (0..<60).map { line in
        func time(_ second: Int) -> String { String(format: "00:%02d:%02d.000", second / 60, second % 60) }
        return "\(time(line * 4)) --> \(time(line * 4 + 4))\nРеплика номер \(line) о том, как звучит ночь"
    }.joined(separator: "\n\n")
}

extension URLSessionConfiguration {
    @objc var onlyFake: [AnyClass]? { [FakeTube.self] }
}
