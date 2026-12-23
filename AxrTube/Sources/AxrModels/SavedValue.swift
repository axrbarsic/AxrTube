import Foundation

/// Одно значение, которое лежит в настройках приложения в виде JSON.
package struct SavedValue<Value: Codable> {
    package let key: String
    package let defaults: UserDefaults

    package init(_ key: String, in defaults: UserDefaults = .standard) {
        (self.key, self.defaults) = (key, defaults)
    }

    /// `nil`, если ничего не записано или запись не читается.
    package func load() -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// Прежняя запись остаётся, если новую не удалось подготовить.
    package func save(_ value: Value) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
