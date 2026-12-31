import AppKit
import Network
import Testing
import WebKit
@testable import WebStage

/// Настоящие страницы: что из рекламы всё же загрузилось. Судит сам движок Brave.
/// `AXR_LISTS=<папка со списками> AXR_PAGES=<файл с адресами> swift test --filter RealPages`
@Suite("Настоящие страницы", .enabled(if: ProcessInfo.processInfo.environment["AXR_PAGES"] != nil)) @MainActor
struct RealPagesTests {
    /// Каждая рамка страницы рассказывает, что она загрузила.
    private final class Ears: NSObject, WKScriptMessageHandler {
        var loaded: [String: (page: String, kind: String)] = [:]
        func userContentController(_ hands: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let about = message.body as? [String: Any], let page = about["page"] as? String else { return }
            for one in about["all"] as? [[String]] ?? [] where one[0].hasPrefix("http") { loaded[one[0]] = (page, one[1]) }
        }
    }

    private static let watch = """
        (() => {
          const send = (all) => { if (all.length) webkit.messageHandlers.ears.postMessage({page: location.href, all}); };
          new PerformanceObserver((news) => send(news.getEntries().filter((one) => one.responseStatus || one.transferSize || one.decodedBodySize)
            .map((one) => [one.name, one.initiatorType]))).observe({type: 'resource', buffered: true});
          addEventListener('load', ({target}) => { if (target && target.src) send([[target.src, target.localName]]); }, true);
        })();
        """
    private static let kinds = ["img": "image", "iframe": "subdocument", "fetch": "xmlhttprequest", "link": "stylesheet", "css": "image", "video": "media", "beacon": "ping"]
    private static let next = """
        (() => { const all = [...document.querySelectorAll('a[href]')].filter((one) => one.host === location.host && one.querySelector('img')
          && /video|watch|embed|film|article|20\\d\\d|\\d{5,}/.test(one.href)); return all.length ? all[Math.min(3, all.length - 1)].href : ''; })()
        """
    private static let press = "for (const one of [document.body, ...document.querySelectorAll('video, [class*=play]')].slice(0, 5)) { try { one.click() } catch (_) {} } 0"

    @Test func nothingFromAdsGetsThrough() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["AXR_LISTS"])
        let pages = try String(contentsOfFile: ProcessInfo.processInfo.environment["AXR_PAGES"]!, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(await WebShield.shared.prepare(folder: folder))
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        // Посредник записывает адреса, к которым страницы обратились на самом деле.
        if let port = ProcessInfo.processInfo.environment["AXR_PROXY"].flatMap(NWEndpoint.Port.init) {
            WKWebsiteDataStore.default().proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: port))]
        }
        let isBare = ProcessInfo.processInfo.environment["AXR_BARE"] != nil
        var total = 0
        await withTaskGroup(of: Int.self) { group in
            for (number, url) in pages.enumerated() { group.addTask { await Self.visit(url, number, isBare) } }
            for await one in group { total += one }
        }
        if let file = ProcessInfo.processInfo.environment["AXR_SEEN"], let text = try? String(contentsOfFile: file, encoding: .utf8) {
            let hosts = Set(text.split(separator: "\n").map(String.init)), engine = WebShield.shared.engine!
            let bad = hosts.filter { host in
                ["script", "subdocument", "xmlhttprequest", "image", "media"].contains { kind in pages.allSatisfy { engine.blocks("https://\(host)/", page: $0, kind: kind) } }
            }
            print("обращались к \(hosts.count) узлам, рекламных \(bad.count): \(bad.sorted().joined(separator: " "))")
            total += isBare ? 0 : bad.count
        }
        print("прорвалось всего: \(total)")
        #expect(isBare || total == 0)
    }

    private static func visit(_ url: String, _ number: Int, _ isBare: Bool) async -> Int {
        let ears = Ears(), engine = WebShield.shared.engine!
        var heard: [String] = []
        let window = WebWindow(url: "about:blank", style: "site", resumes: false, guard: WebShieldTests.guardScript, shield: [:]) { what, _ in heard.append(what) }
        window.page.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        window.page.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"
        if isBare { WebShield.shared.settle(["on": false]) }
        window.page.configuration.userContentController.add(ears, contentWorld: .defaultClient, name: "ears")
        window.shield.wear(WKUserScript(source: watch, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
        window.go(url)
        try? await Task.sleep(for: .seconds(12))
        if let next = try? await window.page.evaluateJavaScript(next) as? String, !next.isEmpty { window.go(next) }
        try? await Task.sleep(for: .seconds(9))
        let before = window.page.url?.host()
        for _ in 0..<3 {
            _ = try? await window.page.evaluateJavaScript(press)
            try? await Task.sleep(for: .seconds(2))
        }
        var bad: [String: Int] = [:]
        for (one, about) in ears.loaded {
            let kind = kinds[about.kind] ?? about.kind
            if engine.blocks(one, page: about.page, kind: kind) { bad["\(kind) \(URL(string: one)?.host() ?? "?")", default: 0] += 1 }
        }
        let count = bad.values.reduce(0, +), away = window.page.url?.host() == before ? "" : ", УВЕЛИ на \(window.page.url?.host() ?? "?")"
        print("страница \(number): загружено \(ears.loaded.count), рекламы \(count), окон не пустили \(heard.count { $0 == "popup" })\(away) \(bad)")
        let state = "JSON.stringify([document.readyState, location.pathname.length, document.body?.innerText.length, document.images.length, document.scripts.length, document.querySelectorAll('video').length, [...document.querySelectorAll('video')].map((one) => [one.readyState, Math.round(one.duration)])])"
        print("  \(number): \((try? await window.page.evaluateJavaScript(state)) ?? "нет ответа") \(heard.filter { $0 != "progress" && $0 != "page" })")
        window.close()
        return count
    }
}
