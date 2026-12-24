import Foundation

/// Складывает сжатые копии журнала в другую папку. Переписывает только то, что изменилось.
package struct JournalMirror: Sendable {
    package let source: URL
    package let target: URL
    /// Сколько дней хранить копии.
    package var days = 14

    package init(from source: URL, to target: URL) { (self.source, self.target) = (source, target) }

    /// `sent` — что и когда уже скопировано; возвращается обновлённый список. Времени самих копий
    /// верить нельзя: iCloud Drive ставит своё.
    package func update(_ files: [URL], sent: [String: Date], now: Date = Date()) throws -> [String: Date] {
        let manager = FileManager.default
        try manager.createDirectory(at: target, withIntermediateDirectories: true)
        var result = sent.filter { name, _ in files.contains { $0.lastPathComponent == name } }
        for file in files {
            let copy = target.appendingPathComponent(file.lastPathComponent + ".z")
            let changed = Self.changed(file) ?? now
            if sent[file.lastPathComponent] == changed, manager.fileExists(atPath: copy.path) { continue }
            let data = try (Data(contentsOf: file) as NSData).compressed(using: .zlib) as Data
            try data.write(to: copy, options: .atomic)
            // Время взято до чтения: записи, добавленные во время копирования, попадут в следующий раз.
            result[file.lastPathComponent] = changed
        }
        removeOld(now: now)
        return result
    }

    package func clear() {
        for copy in copies { try? FileManager.default.removeItem(at: copy) }
    }

    private var copies: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "z" }
    }

    /// По дате в имени: переустановка приложения не должна стирать копии прошлых дней.
    private func removeOld(now: Date) {
        let oldest = Journal.day(now.addingTimeInterval(-Double(days) * 86_400))
        for copy in copies where copy.lastPathComponent.prefix(10) < oldest { try? FileManager.default.removeItem(at: copy) }
    }

    private static func changed(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
