import Foundation
import Testing
import WebKit
@testable import WebStage

@Suite("Браузер на живых страницах", .serialized) @MainActor
struct WebWindowTests {
    private final class Heard {
        var all: [(String, Any?)] = []
        func has(_ what: String) -> Bool { all.contains { $0.0 == what } }
        func last(_ what: String) -> Any? { all.last { $0.0 == what }?.1 }
    }

    private nonisolated static let torrent = Data("d8:announce3:abc4:infod4:name1:aee".utf8)

    private static let site = PaperSite { path, head in
        switch path {
        case "/": .page("""
            <title>Дом</title><body><a id=m href="magnet:?xt=urn:btih:1">m</a> <a id=t href="/get.php?id=1">t</a>
            <a id=new target=_blank href="/second">new</a> <a id=bad href="/guest">bad</a> <a id=turn href="/turn">turn</a>
            <a id=app href="othera:pp">app</a> <a id=zip href="/a.zip">zip</a>
            """, more: ["Set-Cookie": "who=me; Max-Age=9999"])
        case "/second": .page("<title>Вторая</title><body>2")
        case "/night": .page("<title>Ночь</title><style>body{background:#000;color:#eee}</style><body>3")
        case "/tones": .page("""
            <title>Тона</title><style>body{margin:0;background:#000;color:#eee}div{height:100px}</style>
            <div style="background:#fff"></div><div style="background:#5e5e5e"></div><div></div>
            """)
        case "/get.php?id=1" where head.contains("who=me"):
            .init(type: "application/octet-stream", more: ["Content-Disposition": "attachment; filename=\"a.torrent\""], body: torrent)
        case "/guest": .init(more: ["Content-Disposition": "attachment; filename=\"a.torrent\""], body: Data(" <html>войдите".utf8))
        case "/turn": .init(code: 302, more: ["Location": "magnet:?xt=urn:btih:2"])
        case "/a.zip": .init(type: "application/zip", body: Data("PK".utf8))
        default: .init(code: 404)
        }
    }

    private static var root: String?

    private func open(_ path: String = "/", style: String = "site", resumes: Bool = false) async throws -> (WebWindow, Heard) {
        if Self.root == nil { Self.root = await Self.site.open() }
        let heard = Heard()
        let window = WebWindow(url: Self.root! + path, style: style, resumes: resumes) { heard.all.append(($0, $1)) }
        window.page.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        try await wait("открылась") { heard.has("finished") }
        return (window, heard)
    }

    private func wait(_ what: Testing.Comment, _ done: () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(done(), what)
    }

    private func press(_ id: String, _ window: WebWindow) async throws {
        _ = try await window.page.evaluateJavaScript("document.getElementById('\(id)').click(); 0")
    }

    @Test func magnetGoesToThePlayerAndPageStays() async throws {
        let (window, heard) = try await open()
        try await press("m", window)
        try await wait("раздача") { heard.has("torrent") }
        #expect(heard.last("torrent") as? String == "magnet:?xt=urn:btih:1")
        #expect(window.page.title == "Дом" && !heard.has("trouble"))
    }

    @Test func torrentFileComesWithTheSignIn() async throws {
        let (window, heard) = try await open()
        try await press("t", window)
        try await wait("файл") { heard.has("torrent") }
        #expect(heard.last("torrent") as? Data == Self.torrent)
        #expect(!heard.has("trouble") && window.page.title == "Дом")
    }

    @Test func pageInsteadOfFileAsksToSignIn() async throws {
        let (window, heard) = try await open()
        try await press("bad", window)
        try await wait("ответ") { heard.has("note") }
        #expect((heard.last("note") as? String)?.contains("нужно войти") == true)
        #expect(!heard.has("torrent"))
    }

    @Test func linkMayTurnIntoMagnet() async throws {
        let (window, heard) = try await open()
        try await press("turn", window)
        try await wait("раздача") { heard.has("torrent") }
        #expect(heard.last("torrent") as? String == "magnet:?xt=urn:btih:2" && !heard.has("trouble"))
    }

    @Test func newWindowOpensHereButForeignOneDoesNot() async throws {
        let (window, heard) = try await open()
        try await press("new", window)
        try await wait("вторая") { window.page.title == "Вторая" }
        try await wait("назад") { (heard.last("page") as? [String: Any])?["back"] as? Bool == true }
        window.page.configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        _ = try await window.page.evaluateJavaScript("window.open('http://ads.example/x'); 0")
        try await wait("чужое окно") { heard.has("popup") }
        #expect(window.page.title == "Вторая")
    }

    @Test func otherAppsAndFilesStayOut() async throws {
        let (window, heard) = try await open()
        try await press("app", window)
        try await press("zip", window)
        try await wait("отказ") { heard.has("note") }
        #expect(window.page.title == "Дом" && !heard.has("fetching") && !heard.has("trouble"))
    }

    @Test func deadSiteIsExplained() async throws {
        let heard = Heard()
        let window = WebWindow(url: "http://127.0.0.1:9/", style: "site", resumes: false) { heard.all.append(($0, $1)) }
        try await wait("беда") { heard.has("trouble") }
        #expect((heard.last("trouble") as? String)?.isEmpty == false)
        window.close()
    }

    @Test func comesBackToTheSamePlaceWithTheWayBack() async throws {
        let (window, _) = try await open()
        window.go(Self.root! + "/second")
        try await wait("вторая") { window.page.title == "Вторая" }
        window.close()
        let (again, _) = try await open(resumes: true)
        try await wait("там же") { again.page.title == "Вторая" }
        #expect(again.page.canGoBack)
        await WebWindow.forget()
        #expect(WebWindow.kept == nil)
        #expect(await again.page.configuration.websiteDataStore.httpCookieStore.allCookies().filter { $0.name == "who" }.isEmpty)
    }

    /// Светлая страница темнеет, тёмная остаётся собой.
    @Test(arguments: [("/", "dark", true), ("/night", "dark", false), ("/", "matrix", true), ("/", "site", false)])
    func sitesTakeOurColours(path: String, style: String, turns: Bool) async throws {
        let (window, _) = try await open(path, style: style)
        try await Task.sleep(for: .milliseconds(500))
        let filter = try await window.page.evaluateJavaScript("getComputedStyle(document.documentElement).filter") as? String ?? ""
        #expect(filter.contains("invert") == turns)
        #expect(filter.contains("sepia") == (style == "matrix"))
        #expect(try await window.page.evaluateJavaScript("typeof window.axrPaint") as? String == "undefined")
    }

    /// На снимке страницы белое, серое и чёрное стоят в тонах «Матрицы»: текст, линии и фон приложения.
    @Test func matrixTonesMatchTheApp() async throws {
        let (window, _) = try await open("/tones", style: "matrix")
        try await Task.sleep(for: .milliseconds(500))
        let shot = try await window.page.takeSnapshot(configuration: nil)
        let picture = try #require(shot.cgImage(forProposedRect: nil, context: nil, hints: nil))
        var bytes = [UInt8](repeating: 0, count: 390 * 700 * 4)
        let canvas = try #require(CGContext(
            data: &bytes, width: 390, height: 700, bitsPerComponent: 8, bytesPerRow: 390 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        canvas.draw(picture, in: CGRect(x: 0, y: 0, width: 390, height: 700))
        for (y, wanted) in [(50, [150, 245, 174]), (150, [48, 104, 58]), (250, [1, 5, 4])] {
            let start = (y * 390 + 195) * 4, seen = bytes[start..<start + 3].map(Int.init)
            #expect(zip(seen, wanted).allSatisfy { abs($0 - $1) <= 14 }, "на высоте \(y) вышло \(seen), нужно \(wanted)")
        }
    }

    @Test func rulesTellTorrentsFromOtherFiles() {
        #expect(WebRules.mayBeTorrent(url: URL(string: "https://a.org/dl.php?t=1"), name: nil, type: "application/octet-stream"))
        #expect(WebRules.mayBeTorrent(url: nil, name: nil, type: "application/x-bittorrent"))
        #expect(!WebRules.mayBeTorrent(url: URL(string: "https://a.org/film.mkv"), name: nil, type: "application/octet-stream"))
        #expect(!WebRules.mayBeTorrent(url: URL(string: "https://a.org/b"), name: nil, type: "text/html"))
        #expect(WebRules.isSameSite(URL(string: "https://dl.a.org/1")!, URL(string: "https://a.org")))
        #expect(!WebRules.isSameSite(URL(string: "https://b.org/1")!, URL(string: "https://a.org")))
        #expect(!WebRules.isPage(URL(string: "itms-apps://x")!))
    }
}
