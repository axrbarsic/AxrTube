import WebKit

/// Файл .torrent со страницы. Качает сам браузер, поэтому вход на сайт при нём; в «Файлы» ничего не складывается.
@MainActor
final class WebGift: NSObject, WKDownloadDelegate {
    private let say: (String, Any?) -> Void
    private var places: [ObjectIdentifier: URL] = [:]

    init(_ say: @escaping (String, Any?) -> Void) { self.say = say }

    func take(_ download: WKDownload) {
        download.delegate = self
        say("fetching", nil)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        if let code = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) {
            say("note", "Сайт не отдал файл: ошибка \(code)")
            return nil
        }
        guard response.expectedContentLength <= Int64(WebRules.most) else {
            say("note", "Это не файл .torrent")
            return nil
        }
        let place = FileManager.default.temporaryDirectory.appending(path: "web-\(UUID().uuidString).torrent")
        places[ObjectIdentifier(download)] = place
        return place
    }

    /// Бывает, что кнопка «Скачать» ведёт на ссылку magnet.
    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async
        -> WKDownload.RedirectPolicy {
        guard let url = request.url, WebRules.isMagnet(url) else { return .allow }
        say("torrent", url.absoluteString)
        return .cancel
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let place = places.removeValue(forKey: ObjectIdentifier(download)) else { return }
        defer { try? FileManager.default.removeItem(at: place) }
        guard let file = try? Data(contentsOf: place, options: .mappedIfSafe) else { return say("note", Self.lost) }
        if let flaw = WebRules.flaw(in: file) { say("note", flaw) } else { say("torrent", Data(file)) }
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        // Отказались сами: человеку уже сказали.
        guard let place = places.removeValue(forKey: ObjectIdentifier(download)) else { return }
        try? FileManager.default.removeItem(at: place)
        say("note", Self.lost)
    }

    private static let lost = "Файл с сайта не скачался. Попробуйте ещё раз"
}
