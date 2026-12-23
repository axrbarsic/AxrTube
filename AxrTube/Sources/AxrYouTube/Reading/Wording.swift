import Foundation

/// Смысл коротких надписей YouTube: числа, длительность, давность.
package enum Wording {
    // MARK: Числа

    private static let scales: [String: Double] = [
        "k": 1e3, "m": 1e6, "b": 1e9, "тыс": 1e3, "млн": 1e6, "млрд": 1e9,
    ]

    /// Первое число надписи: «1,234 views», «1.5K», «829 тыс.», «1 234 567 просмотров».
    package static func number(_ text: String) -> Int? {
        let pattern = /(\d{1,3}(?:[\s,.\u{A0}\u{202F}]\d{3})+(?!\d)|\d+(?:[.,]\d+)?)[\s\u{A0}\u{202F}]*(тыс|млн|млрд|[KkMmBb]\b)?/
        guard let match = text.firstMatch(of: pattern) else { return nil }
        let digits = String(match.1)
        guard let scale = match.2.flatMap({ scales[$0.lowercased()] }) else {
            return Int(digits.filter(\.isNumber))
        }
        return Double(digits.replacing(",", with: ".")).map { Int(($0 * scale).rounded()) }
            ?? Int(digits.filter(\.isNumber)).map { $0 * Int(scale) }
    }

    package static func isViewCount(_ text: String) -> Bool {
        let text = text.lowercased()
        return ["view", "watching", "просмотр", "зрител"].contains(where: text.contains)
    }

    /// «12:34» или «1:02:03» в секундах.
    package static func duration(_ text: String) -> TimeInterval? {
        let units = text.split(separator: ":").compactMap { Int($0) }
        return 2...3 ~= units.count ? TimeInterval(units.reduce(0) { $0 * 60 + $1 }) : nil
    }

    // MARK: Давность

    private static let ageMarks = [
        "today", "yesterday", " ago", "streamed ", "premiered ", "started ",
        "сегодня", "вчера", " назад", "трансляция ", "премьера ", "началось ",
    ]

    /// Говорит ли надпись о дате выхода. Саму надпись показываем как есть.
    package static func isAge(_ text: String) -> Bool {
        let text = text.lowercased()
        return ageMarks.contains(where: text.contains)
    }

    /// «Scheduled for 5/27/26, 4:00 PM».
    package static func premiereDate(_ text: String) -> Date? {
        let prefix = "Scheduled for "
        guard text.hasPrefix(prefix) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "M/d/yy, h:mm a"
        return format.date(from: text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces))
    }

    /// Подпись о дате выхода в карточке незнакомого вида. Название ролика не
    /// смотрим: в нём слово «вчера» ничего не значит.
    package static func age(in card: JSON) -> String? {
        var found: String?
        card.walk(depth: 10) { name, value in
            if found != nil || name == "title" || name == "headline" { return true }
            found = [value.string, value.text].compactMap(\.self).first {
                (name.hasSuffix("Text") || name == "content" || name == "text") && isAge($0)
            }
            return found != nil
        }
        return found
    }
}

/// Метки времени в описании и комментариях: «0:00», «12:34», «1:02:03».
public func findTimestamps(in text: String) -> [(range: Range<String.Index>, seconds: TimeInterval)] {
    // Соседняя цифра означает, что это часть другого числа.
    text.matches(of: /\d+(?::\d+)+/).compactMap { match in
        let parts = match.output.split(separator: ":")
        guard parts.count <= 3, parts[0].count <= 2, parts.dropFirst().allSatisfy({ $0.count == 2 }),
              let seconds = Wording.duration(String(match.output)) else { return nil }
        return (match.range, seconds)
    }
}
