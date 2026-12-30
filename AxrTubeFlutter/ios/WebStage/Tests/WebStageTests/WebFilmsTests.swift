import AppKit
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
        func parts(_ name: String) -> [String] {
            let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../lib/web/\(name).dart")
            let all = (try? String(contentsOf: file, encoding: .utf8))?.components(separatedBy: "'''") ?? []
            return all.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        }
        let main = parts("film_watcher"), lists = parts("film_lists"), mirror = parts("film_mirror")
        // Порядок тот же, что в приложении: начало, списки, плееры, зеркало, события.
        return main.count == 3 ? main[0] + lists.joined() + main[1] + mirror.joined() + main[2] + "})();" : ""
    }()

    private static let site = PaperSite { path, head in
        func player(_ script: String) -> PaperSite.Answer { .page("<title>Кино</title><body><video id=v width=320 height=180></video><script>\(script)</script>") }
        let blob = "v.src = URL.createObjectURL(new Blob(['x'], {type: 'video/mp4'}));"
        return switch path {
        case "/plain": .page("<title>Кино</title><body><video id=v width=320 height=180 src='/film.mp4?x=1'></video>", more: ["Set-Cookie": "who=me; Max-Age=9999"])
        // Так работает hls.js: главный список, потом список качества, а в плеере только blob.
        case "/hls": player("fetch('/master').then(r => r.text()).then(() => fetch('/low.m3u8')).then(r => r.text()).then(() => { \(blob) ready = 1; })")
        // Свой список узнан первым, а последним страница спросила чужой.
        case "/two": player("fetch('/master').then(() => fetch('/low.m3u8')).then(() => fetch('/other.m3u8')).then(r => r.text()).then(() => { \(blob) setTimeout(() => ready = 1, 50); })")
        case "/other.m3u8": .init(type: "application/vnd.apple.mpegurl", body: Data("#EXTM3U\n#EXTINF:90,\n1.ts\n#EXT-X-ENDLIST\n".utf8))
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
        // Настоящий звук на минуту вместо видео: его можно пускать, перематывать и менять.
        case "/live": player("Object.defineProperty(document, 'hidden', {value: false}); turn = 0; put = () => { v.src = '/sound?' + ++turn; return new Promise(r => v.onloadedmetadata = r); }; v.preload = 'auto'; put().then(() => ready = 1, e => problem = e);")
        case let one where one.hasPrefix("/sound"): piece(of: sound, head)
        case "/master": .init(type: "text/plain", body: Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nlow.m3u8\n".utf8))
        case "/low.m3u8": .init(type: "application/vnd.apple.mpegurl", body: Data("#EXTM3U\n#EXTINF:4,\n1.ts\n#EXT-X-ENDLIST\n".utf8))
        case "/cut.mpd": .init(type: "application/dash+xml", body: Data("<?xml version='1.0'?><MPD></MPD>".utf8))
        default: .init(code: 404)
        }
    }

    /// Плеер берёт файл кусками, иначе перематывать отказывается.
    nonisolated private static func piece(of all: Data, _ head: String) -> PaperSite.Answer {
        guard let range = head.firstMatch(of: #/(?i)range: bytes=(\d+)-(\d*)/#), let from = Int(range.1), from < all.count else {
            return .init(type: "audio/wav", more: ["Accept-Ranges": "bytes"], body: all)
        }
        let to = min(Int(range.2) ?? all.count - 1, all.count - 1)
        return .init(code: 206, type: "audio/wav", more: ["Accept-Ranges": "bytes", "Content-Range": "bytes \(from)-\(to)/\(all.count)"], body: all[from...to])
    }

    nonisolated private static let sound: Data = {
        func little(_ value: UInt32, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }) }
        let count: UInt32 = 8000 * 60
        var all = Data("RIFF".utf8) + little(36 + count, 4) + Data("WAVEfmt ".utf8)
        all += little(16, 4) + little(1, 2) + little(1, 2) + little(8000, 4) + little(8000, 4) + little(1, 2) + little(8, 2)
        return all + Data("data".utf8) + little(count, 4) + Data(repeating: 128, count: Int(count))
    }()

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
        let why = try? await window.page.evaluateJavaScript("JSON.stringify([v.src, v.readyState, v.networkState, v.error && v.error.message, String(window.problem)])")
        Issue.record("плеер не собрался: \(why ?? "")")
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

    /// Без окна WebKit видео не грузит вовсе. Окно за краем экрана и никого не беспокоит.
    private func frame(_ window: WebWindow) -> NSWindow {
        let frame = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 390, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
        frame.isReleasedWhenClosed = false
        frame.contentView = window.page
        frame.orderBack(nil)
        return frame
    }

    private func number(_ script: String, _ window: WebWindow) async throws -> Double {
        (try await window.page.evaluateJavaScript(script) as? NSNumber)?.doubleValue ?? -1
    }

    private func until(_ script: String, _ window: WebWindow) async throws {
        for _ in 0..<200 {
            if try await number(script, window) == 1 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("не дождались: \(script)")
    }

    private func pass(_ word: String, _ window: WebWindow) { _ = window.obey("pass", "\"axr-\(word.replacing("\"", with: "\\\""))\"") }

    @Test func pageKeepsStepWithTheTelevision() async throws {
        let (window, heard) = try await open("/live")
        let frame = frame(window)
        defer { frame.close() }
        try await ready(window)
        try await run("v.play()", window)
        try await until("+(v.currentTime > 0)", window)
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        let mark = heard.last("full")!["mark"] as! String
        #expect(!mark.isEmpty)
        // Телевизор ещё открывает: здесь тихо и на месте. Своя пауза на телевизор не уходит.
        pass("tie:{\"mark\":\"\(mark)\",\"plays\":false,\"at\":1}", window)
        try await until("+(v.paused && v.muted)", window)
        // Заиграл с тридцатой секунды: страница догоняет сама.
        pass("tie:{\"mark\":\"\(mark)\",\"plays\":true,\"at\":30}", window)
        try await until("+(!v.paused && v.currentTime > 29)", window)
        try await Task.sleep(for: .milliseconds(200))
        #expect(["pause", "play", "seek", "small"].allSatisfy { heard.last($0) == nil })
        // Плеер сайта чуть подтолкнул видео — молчим. Человек перемотал и нажал паузу — говорим.
        try await run("v.currentTime += 0.4", window)
        try await Task.sleep(for: .milliseconds(200))
        #expect(heard.last("seek") == nil)
        try await run("v.currentTime = 50", window)
        try await wait("перемотка") { heard.last("seek") != nil }
        #expect(heard.last("seek")?["mark"] as? String == mark)
        try await run("v.pause()", window)
        try await wait("пауза") { heard.last("pause") != nil }
        // Старый ответ телевизора нажатое человеком не отменяет.
        pass("tie:{\"mark\":\"\(mark)\",\"plays\":true,\"at\":31}", window)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await number("+v.paused", window) == 1)
        #expect(try await number("v.currentTime", window) > 49)
        // Вышли из полного экрана: звук возвращается, место телевизора.
        try await run("v.dispatchEvent(new Event('webkitendfullscreen'))", window)
        try await wait("вышли") { heard.last("small") != nil }
        pass("free:{\"at\":10}", window)
        try await until("+(!v.muted && Math.abs(v.currentTime - 10) < 2)", window)
    }

    @Test func nextVideoInTheSamePlayerGoesByItself() async throws {
        let (window, heard) = try await open("/live")
        let frame = frame(window)
        defer { frame.close() }
        try await ready(window)
        try await run("v.play()", window)
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        let mark = heard.last("full")!["mark"] as! String
        pass("tie:{\"mark\":\"\(mark)\",\"plays\":true,\"at\":0}", window)
        try await until("+v.muted", window)
        heard.films = []
        try await run("put().then(() => v.play())", window)
        try await wait("следующее") { heard.last("full") != nil }
        #expect(heard.last("full")?["mark"] as? String != mark)
        #expect(heard.last("swap") != nil)
        #expect(try await number("+v.muted", window) == 1)
        // Телевизор отказался: видео остаётся здесь и со звуком.
        pass("free:{\"at\":-2}", window)
        try await until("+!v.muted", window)
    }

    @Test func listIsFoundByItsLength() async throws {
        let (window, heard) = try await open("/two")
        try await ready(window)
        try await run("Object.defineProperty(v, 'duration', {value: 4})", window)
        try await run(Self.full, window)
        try await wait("полный экран") { heard.last("full") != nil }
        #expect(heard.last("full")?["url"] as? String == Self.root! + "/master", "прошлый ролик длиннее")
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
