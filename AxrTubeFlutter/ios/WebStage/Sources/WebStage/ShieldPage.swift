import WebKit

/// Защита одного окна.
@MainActor
final class ShieldPage: NSObject, WKScriptMessageHandlerWithReply {
    private static let road = "axrShield"
    private let hands: WKUserContentController
    private var base: [WKUserScript] = []
    private var patches: [String: WKUserScript] = [:]

    init(_ hands: WKUserContentController) { self.hands = hands }

    /// Всё, что окно вставляет в страницы само, ставится отсюда: при смене заплаток это надо вернуть на место.
    /// Спросить скрипты у системы нельзя: она отдаёт их без «своего мира».
    func wear(_ script: WKUserScript) {
        base.append(script)
        hands.addUserScript(script)
    }

    func settle(guard script: String) {
        guard !script.isEmpty else { return }
        // Отдельный мир: сайт не видит, что его прибирают.
        wear(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
        hands.addScriptMessageHandler(self, contentWorld: .defaultClient, name: Self.road)
    }

    func leave() { hands.removeScriptMessageHandler(forName: Self.road, contentWorld: .defaultClient) }

    /// Страница вот-вот откроется: правила и заплатки должны встать раньше неё.
    func meet(_ url: URL, isMain: Bool, page: URL?) {
        let shield = WebShield.shared, isGuarded = shield.guards(isMain ? url : page)
        if isMain {
            hands.removeAllContentRuleLists()
            if isGuarded { shield.rules.forEach(hands.add) }
            if !patches.isEmpty {
                patches = [:]
                hands.removeAllUserScripts()
                base.forEach(hands.addUserScript)
            }
        }
        guard isGuarded, let host = url.host(), url.scheme?.hasPrefix("http") == true, patches[host] == nil, let engine = shield.engine else { return }
        let about = (try? JSONSerialization.jsonObject(with: Data(engine.page(url.absoluteString).utf8))) as? [String: Any]
        guard let script = about?["script"] as? String, !script.isEmpty else { return }
        let patch = WKUserScript(source: Self.wrap(script, for: host), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)
        patches[host] = patch
        hands.addUserScript(patch)
    }

    static func wrap(_ script: String, for host: String) -> String {
        "if (location.hostname === '\(host.replacing("'", with: ""))') (() => { try {\n\(script)\n} catch (_) {} })();"
    }

    func userContentController(_ hands: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard WebShield.shared.guards(message.webView?.url), let engine = WebShield.shared.engine, let text = message.body as? String,
              let about = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        else { return ("null", nil) }
        let url = about["url"] as? String ?? "", isPage = about["what"] as? String == "page"
        return (await Task.detached { isPage ? engine.page(url) : engine.names(text) }.value, nil)
    }
}
