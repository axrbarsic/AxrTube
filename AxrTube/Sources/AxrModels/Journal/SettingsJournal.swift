import Foundation

/// Настройки словами для журнала: многие глюки видны только при одном сочетании настроек.
package enum SettingsJournal {
    package static func describe(_ settings: AppSettings) -> [String: String] {
        var found: [String: String] = [:]
        for field in Mirror(reflecting: settings).children {
            guard let name = field.label else { continue }
            // Названия каналов — личное: пишется только их число.
            let list = field.value as? any Collection
            found[name] = list != nil && !(field.value is String) ? "\(list!.count) шт." : short(field.value)
        }
        return found
    }

    /// Чем настройки отличаются от прежних; `nil`, если ничем заметным.
    package static func changes(from old: AppSettings, to new: AppSettings) -> String? {
        let (old, new) = (describe(old), describe(new))
        let changed = new.keys.sorted().filter { old[$0] != new[$0] }.map { "\($0): \(old[$0] ?? "—") → \(new[$0] ?? "—")" }
        return changed.isEmpty ? nil : changed.joined(separator: ", ")
    }

    /// Всё, что пользователь поменял у себя относительно новой установки.
    package static func summary(_ settings: AppSettings) -> String {
        changes(from: AppSettings(), to: settings) ?? "всё по умолчанию"
    }

    private static func short(_ value: Any) -> String {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return "\(value)" }
        return mirror.children.first.map { "\($0.value)" } ?? "нет"
    }
}
