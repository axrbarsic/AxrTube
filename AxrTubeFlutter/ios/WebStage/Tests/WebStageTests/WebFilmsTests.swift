import Foundation
import Testing
import WebKit
@testable import WebStage

/// Разные плееры на живых страницах: какой адрес узнаёт наблюдатель.
@Suite("Видео на страницах", .serialized) @MainActor
struct WebFilmsTests {
    private final class Heard {
        var films: [[String: Any]] = []
        var isOpen = false
        func last(_ what: String) -> [String: Any]? { films.last { $0["what"] as? String == what } }
    }

    /// Тот же текст, что уходит в приложение.
    private static let watcher: String = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../lib/web/film_watcher.dart")
        return (try? String(contentsOf: file, encoding: .utf8))?.components(separatedBy: "'''").dropFirst().first ?? ""
    }()

    private static let site = PaperSite { path, _ in
        func player(_ script: String) -> PaperSite.Answer { .page("<title>Кино</title><body><video id=v width=320 height=180></video><script>\(script)</script>") }
        let blob = "v.src = URL.createObjectURL(new Blob(['x'], {type: 'video/mp4'}));"
        return switch path {
        case "/plain": .page("<title>Кино</title><body><video id=v width=320 height=180 src='/film.mp4?x=1'></video>", more: ["Set-Cookie": "who=me; Max-Age=9999"])
        // Так работает hls.js: главный список, потом список качества, а в плеере только blob.
        case "/hls": player("fetch('/master').then(r => r.text()).then(() => fetch('/low.m3u8')).then(r => r.text()).then(() => { \(blob) ready = 1; })")
        case "/xhr": player("""
            const x = new XMLHttpRequest(); x.open('GET', '/cut.mpd'); x.responseType = 'arraybuffer';
            x.onload = () => { \(blob) setTimeout(() => ready = 1, 50); }; x.send();
            """)
        case "/secret": player("\(blob) ready = 1;")
        case "/frame": .page("<title>Снаружи</title><body><iframe id=f width=340 height=200 allowfullscreen src='/hls'></iframe>")
        case "/hidden": .page("""
            <title>Кино</title><body><my-player id=p></my-player><script>
            document.getElementById('p').attachShadow({mode: 'open'}).innerHTML = '<video width=320 height=180 src="/film.mp4"></video>';</script>
            """)
        case "/master": .init(type: "text/plain", body: Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nlow.m3u8\n".utf8))
        case "/low.m3u8": .init(type: "application/vnd.apple.mpegurl", body: Data("#EXTM3U\n#EXTINF:4,\n1.ts\n".utf8))
        case "/cut.mpd": .init(type: "application/dash+xml", body: Data("<?xml version='1.0'?><MPD></MPD>".utf8))
        default: .init(code: 404)
        }
    }

    private static var root: String?

    private func open(_ path: String) async throws -> (WebWindow, Heard) {
        try #require(!Self.watcher.isEmpty)
        if Self.root == nil { Self.root = await Self.site.open() }
        let heard = Heard()
        let window = WebWindow(url: Self.root! + path, style: "site", resumes: false, watcher: Self.watcher) {
            if $0 == "film", let about = $1 as? [String: Any] { heard.films.append(about) }
            if $0 == "finished" { heard.isOpen = true }
        }
        window.page.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        try await wait("открылась") { heard.isOpen }
        return (window, heard)
    }

    private func wait(_ what: Testing.Comment, _ done: () -> Bool) async throws {
        for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(done(), what)
    }

    private func run(_ script: String, _ window: WebWindow) async throws { _ = try await window.page.evaluateJavaScript(script + "; 0") }

    private func ready(_ window: WebWindow, in place: String = "window") async throws {
        for _ in 0..<300 {
            if try await window.page.evaluateJavaScript("\(place).ready === 1") as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("плеер не собрался")
    }

    private static let full = "v.dispatchEvent(new Event('webkitbeginfullscreen'))"

    @Test func plainFileComesWithTheSignIn() async throws {
        let (window, heard) = try await open("/plain")
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        let film = heard.last("full")!
        #expect(film["url"] as? String == Self.root! + "/film.mp4?x=1")
        #expect(film["kind"] as? String == "file" && film["title"] as? String == "Кино")
        #expect((film["cookie"] as? String)?.contains("who=me") == true)
        #expect((film["agent"] as? String)?.contains("Mozilla") == true)
    }

    @Test func playerThatCutsVideoItselfGivesTheMainList() async throws {
        let (window, heard) = try await open("/hls")
        try await ready(window)
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        #expect(heard.last("full")?["url"] as? String == Self.root! + "/master")
        #expect(heard.last("full")?["kind"] as? String == "hls")
    }

    @Test func oldRequestsAreSeenToo() async throws {
        let (window, heard) = try await open("/xhr")
        try await ready(window)
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        #expect(heard.last("full")?["url"] as? String == Self.root! + "/cut.mpd")
        #expect(heard.last("full")?["kind"] as? String == "dash")
    }

    @Test func nestedPlayerSpeaksForItself() async throws {
        let (window, heard) = try await open("/frame")
        try await ready(window, in: "f.contentWindow")
        try await run("f.contentWindow." + Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        #expect(heard.last("full")?["url"] as? String == Self.root! + "/master")
        #expect(heard.last("full")?["page"] as? String == Self.root! + "/hls")
    }

    @Test func hiddenAddressIsSaidHonestly() async throws {
        let (window, heard) = try await open("/secret")
        try await ready(window)
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        #expect(heard.last("full")?["url"] as? String == "")
    }

    @Test func buttonAsksForTheVideoEvenInsideOfOwnTags() async throws {
        let (window, heard) = try await open("/hidden")
        // Видео не грузится, поэтому место подставляем сами.
        try await run("Object.defineProperty(p.shadowRoot.querySelector('video'), 'currentTime', {value: 42})", window)
        #expect(window.obey("ask", nil))
        try await wait("ответ") { heard.last("told") != nil }
        #expect(heard.last("told")?["at"] as? Double == 42)
        #expect(heard.last("told")?["url"] as? String == Self.root! + "/film.mp4")
        try await run("p.shadowRoot.querySelector('video').dispatchEvent(new Event('webkitbeginfullscreen'))", window)
        try await wait("полный экран") { heard.last("full") != nil }
    }

    @Test func calmStopsNestedPlayers() async throws {
        let (window, _) = try await open("/frame")
        try await ready(window, in: "f.contentWindow")
        try await run("f.contentWindow.v.pause = () => { isCalm = 1 }; f.contentWindow.v.webkitExitFullscreen = () => {}", window)
        try await run("f.contentWindow.eval('v.pause = () => { parent.isCalm = 1 }')", window)
        #expect(window.obey("calm", nil))
        for _ in 0..<100 {
            if try await window.page.evaluateJavaScript("window.isCalm === 1") as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("вложенный плеер не замолчал")
    }

    @Test func cookiesGoOnlyWhereTheyBelong() throws {
        func cookie(_ name: String, _ domain: String, path: String = "/", secure: Bool = false) -> HTTPCookie {
            var about: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "1", .domain: domain, .path: path]
            if secure { about[.secure] = "TRUE" }
            return HTTPCookie(properties: about)!
        }
        let all = [cookie("a", ".b.org"), cookie("c", "x.org"), cookie("d", "cdn.b.org", path: "/v"), cookie("e", ".b.org", secure: true), cookie("f", "b.org")]
        #expect(WebFilms.words(all, for: URL(string: "http://cdn.b.org/v/1.mp4")!) == "a=1; d=1")
        #expect(WebFilms.words(all, for: URL(string: "https://cdn.b.org/vv")!) == "a=1; e=1")
        #expect(WebFilms.words(all, for: URL(string: "https://notb.org/")!) == "")
    }
}
