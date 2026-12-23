import Foundation

/// Ответ YouTube, по которому можно идти, не проверяя каждый шаг: отсутствующее
/// поле даёт пустое значение, а не ошибку.
package struct JSON {
    package let raw: Any?

    package init(_ raw: Any?) { self.raw = raw }

    package subscript(_ path: String...) -> JSON {
        JSON(path.reduce(raw) { ($0 as? [String: Any])?[$1] })
    }

    package var exists: Bool { raw != nil }
    package var string: String? { raw as? String }
    package var bool: Bool? { raw as? Bool }
    package var list: [JSON] { (raw as? [Any] ?? []).map(JSON.init) }

    /// Число могут прислать и строкой.
    package var double: Double? { (raw as? NSNumber)?.doubleValue ?? string.flatMap(Double.init) }
    package var int: Int? { (raw as? NSNumber)?.intValue ?? string.flatMap { Int($0) } }

    /// Надпись в любом из трёх видов, которыми пользуется YouTube.
    package var text: String? {
        if let text = self["simpleText"].string ?? self["content"].string { return text }
        guard let runs = self["runs"].raw as? [Any] else { return nil }
        return runs.compactMap { JSON($0)["text"].string }.joined()
    }

    package var url: URL? { string.flatMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) } }

    /// Самая крупная картинка набора: YouTube перечисляет их по возрастанию.
    package var picture: URL? { (self["thumbnails"].list.last ?? self["sources"].list.last)?["url"].url }

    /// Обходит все вложенные поля. Если `visit` вернул `true`, поле разобрано и
    /// внутрь заходить не нужно.
    package func walk(depth: Int = 60, _ visit: (String, JSON) -> Bool) {
        guard depth > 0 else { return }
        if let fields = raw as? [String: Any] {
            for (name, value) in fields where !visit(name, JSON(value)) { JSON(value).walk(depth: depth - 1, visit) }
        } else if let items = raw as? [Any] {
            for item in items { JSON(item).walk(depth: depth - 1, visit) }
        }
    }

    /// Все поля с этим именем, на любой глубине.
    package func all(_ name: String) -> [JSON] {
        var found: [JSON] = []
        walk { key, value in
            if key == name { found.append(value) }
            return key == name
        }
        return found
    }

    package func first(_ name: String) -> JSON? {
        var found: JSON?
        walk { key, value in
            if found == nil, key == name { found = value }
            return found != nil
        }
        return found
    }
}
