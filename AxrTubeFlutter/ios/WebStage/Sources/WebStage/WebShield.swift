import WebKit

/// Защита от рекламы: одна на все окна. Запросы страниц сверяет сама система по готовым правилам,
/// а что спрятать на странице и чем залатать плеер, говорит движок.
@MainActor
public final class WebShield {
    public static let shared = WebShield()

    /// Больше правил в одном списке система не берёт (150 тысяч), а меньшие собирает бережнее к памяти.
    private static let most: Int32 = 60_000

    private(set) var engine: ShieldEngine?
    private(set) var rules: [WKContentRuleList] = []
    private(set) var isOn = true
    private var open: Set<String> = []

    /// Что решил человек: включена ли защита и на каких сайтах её нет.
    func settle(_ about: [String: Any]) {
        isOn = about["on"] as? Bool ?? true
        open = Set(about["open"] as? [String] ?? [])
    }

    func guards(_ url: URL?) -> Bool {
        guard isOn, engine != nil, let host = url?.host() else { return false }
        return !open.contains(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
    }

    /// Страница рекламы: сайт уводит на неё сам или вместо ссылки, на которую нажали.
    func isTrap(_ url: URL, page: URL?) -> Bool {
        guard let page, let engine, guards(page), !WebRules.isSameSite(url, page) else { return false }
        // Правил для целых страниц в списках мало: чужой адрес, который не пустили бы и рамкой, — тоже реклама.
        return ["document", "subdocument"].contains { engine.blocks(url.absoluteString, page: page.absoluteString, kind: $0) }
    }

    /// Собрать движок из списков, если они новее, и поставить на стражу.
    public func prepare(folder: String) async -> Bool {
        let place = URL(filePath: folder)
        let stamp = (try? FileManager.default.attributesOfItem(atPath: place.appending(path: "about.json").path)[.modificationDate] as? Date)
            .map { String(Int($0.timeIntervalSince1970)) } ?? "0"
        let made = await Task.detached(priority: .utility) { () -> (ShieldEngine, [URL])? in
            func parts() -> [URL] {
                let all = (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? []
                return all.filter { $0.lastPathComponent.hasPrefix("rules-") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            }
            if let ready = ShieldEngine(folder: place), !parts().isEmpty { return (ready, parts()) }
            guard ShieldEngine.build(folder: place, most: Self.most) != nil, let fresh = ShieldEngine(folder: place) else { return nil }
            return (fresh, parts())
        }.value
        guard let (engine, parts) = made, let store = WKContentRuleListStore.default() else { return false }
        var rules: [WKContentRuleList] = []
        for (turn, part) in parts.enumerated() {
            let name = "axr-\(stamp)-\(turn)"
            if let ready = try? await store.contentRuleList(forIdentifier: name) { rules.append(ready); continue }
            guard let text = try? String(contentsOf: part, encoding: .utf8) else { continue }
            if let fresh = try? await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: text) { rules.append(fresh) }
        }
        let kept = Set(rules.map(\.identifier))
        for old in await store.availableIdentifiers() ?? [] where old.hasPrefix("axr-") && !kept.contains(old) {
            try? await store.removeContentRuleList(forIdentifier: old)
        }
        (self.engine, self.rules) = (engine, rules)
        return !rules.isEmpty
    }
}
