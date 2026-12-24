import Foundation

/// Помнит, чем занималось приложение, чтобы после сбоя следующий запуск об этом узнал.
package struct LaunchMark: Codable, Equatable, Sendable {
    package var version: String
    package var isOnScreen: Bool
    package var hadMemoryWarning = false

    package init(version: String, isOnScreen: Bool) { (self.version, self.isOnScreen) = (version, isOnScreen) }

    /// Что сказать о прошлом запуске. Закрытие в фоне обычно и незаметно, поэтому молчим.
    package func verdict(current: String) -> String? {
        guard isOnScreen else { return nil }
        if version != current { return "Прошлый запуск версии \(version) прерван обновлением до \(current)" }
        return "Прошлый запуск оборвался прямо на экране" + (hadMemoryWarning ? ", перед этим не хватало памяти" : "")
    }
}
