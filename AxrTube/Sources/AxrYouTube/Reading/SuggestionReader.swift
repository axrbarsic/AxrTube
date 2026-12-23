import Foundation

/// Подсказки поиска. Ответ — вызов функции, внутри которого `[запрос, [[подсказка, …], …]]`.
enum SuggestionReader {
    static func suggestions(_ answer: String) -> [String] {
        guard let start = answer.firstIndex(of: "["), let end = answer.lastIndex(of: "]"), start < end,
              let parts = try? JSONSerialization.jsonObject(with: Data(answer[start...end].utf8)) as? [Any],
              parts.count > 1 else { return [] }
        return JSON(parts[1]).list.compactMap { $0.list.first?.string }
    }
}
