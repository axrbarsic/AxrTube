import AppKit
import Testing
import WebKit
@testable import WebStage

/// Живые страницы с рекламой: что до них дошло и что на них видно.
@Suite("Защита от рекламы", .serialized) @MainActor
struct WebShieldTests {
    nonisolated(unsafe) private static var asked: [String] = []
    nonisolated private static let lock = NSLock()

    private static let site = PaperSite { path, _ in
        lock.withLock { asked.append(path) }
        return switch path {
        case "/page": .page("""
            <title>Кино</title><body><div class="banner-top" id=a>реклама</div><div class=film id=b>фильм</div>
            <div class=row id=c>Реклама 18+</div><div class=row id=d>серия</div>
            <script>before = window.ads</script><script src="/ads/show.js"></script><script src="/player.js"></script>
            <script>setTimeout(() => { const one = document.createElement('div'); one.className = 'late-ad'; one.id = 'e'; one.textContent = '!'; document.body.append(one); }, 100)</script>
            """)
        case "/ads/show.js": .init(type: "text/javascript", body: Data("shown = 1".utf8))
        case "/player.js": .init(type: "text/javascript", body: Data("player = 1".utf8))
        case "/trap": .page("<title>Ловушка</title><body><script>setTimeout(() => { location.href = 'http://localhost:' + location.port + '/casino' }, 50)</script>")
        case "/casino": .page("<title>Казино</title>")
        default: .init(code: 404)
        }
    }

    private static let list = """
        /ads/*$script
        ||localhost^$document
        ##.banner-top
        ##.late-ad
        127.0.0.1##.row:has-text(Реклама)
        127.0.0.1##+js(set-constant, ads, false)
        """

    /// Тот же текст, что уходит в приложение.
    private static let guardScript: String = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../lib/web/page_guard.dart")
        let all = (try? String(contentsOf: file, encoding: .utf8))?.components(separatedBy: "'''") ?? []
        return all.enumerated().filter { $0.offset % 2 == 1 }.map(\.element).joined() + "})();"
    }()

    private static var root: String?

    private func ready() async throws -> String {
        if Self.root == nil {
            let folder = FileManager.default.temporaryDirectory.appending(path: "axr-shield-\(ProcessInfo.processInfo.processIdentifier)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(Self.list.utf8).write(to: folder.appending(path: "brave-00.txt"))
            // Заплатка ставит постоянное значение, как настоящая.
            let patch = Data("window['{{1}}'] = '{{2}}' === 'false' ? false : '{{2}}';".utf8).base64EncodedString()
            try Data(#"[{"name":"set-constant.js","aliases":[],"kind":"template","content":"\#(patch)"}]"#.utf8).write(to: folder.appending(path: "resources.json"))
            try Data("{}".utf8).write(to: folder.appending(path: "about.json"))
            #expect(await WebShield.shared.prepare(folder: folder.path))
            // Второй раз готовое просто открывается.
            #expect(await WebShield.shared.prepare(folder: folder.path))
            Self.root = await Self.site.open()
        }
        Self.lock.withLock { Self.asked = [] }
        return Self.root!
    }

    private func open(_ path: String, _ choice: [String: Any] = [:]) async throws -> (WebWindow, () -> [String]) {
        let root = try await ready()
        var heard: [String] = []
        let window = WebWindow(url: root + path, style: "site", resumes: false, guard: Self.guardScript, shield: choice) { what, _ in heard.append(what) }
        window.page.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        for _ in 0..<300 where !heard.contains("finished") { try await Task.sleep(for: .milliseconds(20)) }
        return (window, { heard })
    }

    private func see(_ script: String, _ window: WebWindow) async throws -> String {
        try await window.page.evaluateJavaScript("String(\(script))") as? String ?? "ничего"
    }
    /// Какие из блоков видны: «bd» — только фильм и серия.
    private func seen(_ window: WebWindow, until wanted: String) async throws -> String {
        let ask = "[...'abcde'].filter((id) => (document.getElementById(id) || {}).offsetHeight > 0).join('')"
        for _ in 0..<150 {
            let late = try await see("!!document.getElementById('e')", window), now = try await see(ask, window)
            if late == "true", now == wanted { return now }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try await see(ask, window)
    }

    @Test func adsNeitherLoadNorShow() async throws {
        let (window, _) = try await open("/page")
        // Спрятано по имени, по словам внутри и то, что появилось позже.
        #expect(try await seen(window, until: "bd") == "bd")
        #expect(try await see("before", window) == "false", "заплатка раньше кода страницы")
        #expect(try await see("[window.shown, window.player]", window) == ",1")
        #expect(Self.lock.withLock { !Self.asked.contains("/ads/show.js") && Self.asked.contains("/player.js") })
    }

    @Test func siteMayBeAllowedAndProtectionTurnedOff() async throws {
        for choice in [["on": true, "open": ["127.0.0.1"]], ["on": false]] as [[String: Any]] {
            let (window, heard) = try await open("/page", choice)
            #expect(try await seen(window, until: "abcde") == "abcde")
            #expect(try await see("[window.shown, before]", window) == "1,")
            // Включили обратно: та же страница открывается уже без рекламы.
            let before = heard().count
            #expect(window.obey("shield", ["on": true, "open": [String]()] as [String: Any]))
            for _ in 0..<200 where !heard().dropFirst(before).contains("finished") { try await Task.sleep(for: .milliseconds(20)) }
            #expect(try await see("window.shown", window) == "undefined")
        }
    }

    @Test func pageDoesNotRunAwayToAds() async throws {
        let (window, heard) = try await open("/trap")
        for _ in 0..<100 where !heard().contains("popup") { try await Task.sleep(for: .milliseconds(20)) }
        #expect(heard().contains("popup") && window.page.title == "Ловушка")
    }

    @Test func personMayGoAnywhere() async throws {
        let (window, heard) = try await open("/page")
        window.go(Self.root!.replacing("127.0.0.1", with: "localhost") + "/casino")
        for _ in 0..<100 where window.page.title != "Казино" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(window.page.title == "Казино" && !heard().contains("popup") && !heard().contains("trouble"))
    }
}
