import WebKit

/// Видео на страницах: слушает наблюдателя, который живёт в каждой странице и каждом вложенном плеере.
@MainActor
final class WebFilms: NSObject, WKScriptMessageHandler {
    private static let road = "axrFilm"
    private let say: (String, Any?) -> Void

    init(_ say: @escaping (String, Any?) -> Void) { self.say = say }

    func settle(in hands: WKUserContentController, watcher: String, wear: (WKUserScript) -> Void) {
        guard !watcher.isEmpty else { return }
        // Спросить плеер, откуда он берёт видео, можно только из мира самой страницы.
        wear(WKUserScript(source: watcher, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        hands.add(self, contentWorld: .page, name: Self.road)
    }

    func leave(_ hands: WKUserContentController) { hands.removeScriptMessageHandler(forName: Self.road, contentWorld: .page) }

    func userContentController(_ hands: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String, var about = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return }
        guard let url = (about["url"] as? String).flatMap(URL.init(string:)), url.host() != nil, let store = message.webView?.configuration.websiteDataStore
        else { return say("film", about) }
        // Часть сайтов отдаёт видео только тому, кто вошёл.
        store.httpCookieStore.getAllCookies { [say] all in
            MainActor.assumeIsolated {
                about["cookie"] = Self.words(all, for: url)
                say("film", about)
            }
        }
    }

    static func words(_ all: [HTTPCookie], for url: URL) -> String {
        let host = url.host()?.lowercased() ?? "", path = url.path().isEmpty ? "/" : url.path()
        return all.filter { one in
            let domain = one.domain.lowercased(), bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
            let isHere = host == bare || domain.hasPrefix(".") && host.hasSuffix("." + bare)
            let place = one.path.hasSuffix("/") ? one.path : one.path + "/"
            return isHere && (path + "/").hasPrefix(place) && (!one.isSecure || url.scheme == "https")
        }
        .map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }
}

extension WebWindow {
    /// Просьба всем плеерам страницы, в том числе вложенным.
    func tellFilms(_ word: String) { page.evaluateJavaScript("postMessage('axr-\(word)', '*'); 0") }

    /// Видео ушло на телевизор: здесь оно закрывает полный экран и замолкает.
    func calm() {
        page.closeAllMediaPresentations()
        page.pauseAllMediaPlayback()
        tellFilms("calm")
    }
}
