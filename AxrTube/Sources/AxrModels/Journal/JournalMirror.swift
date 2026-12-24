import Foundation

/// Складывает сжатые копии журнала в другую папку. Переписывает только то, что изменилось.
package struct JournalMirror: Sendable {
    package let source: URL
    package let target: URL
    /// Сколько дней хранить копии.
    package var days = 14

    package init(from source: URL, to target: URL) { (self.source, self.target) = (source, target) }

    /// Возвращает, сколько файлов обновлено.
    @discardableResult
    package func update(_ files: [URL], now: Date = Date()) throws -> Int {
        let manager = FileManager.default
        try manager.createDirectory(at: target, withIntermediateDirectories: true)
        var updated = 0
        for file in files {
            let copy = target.appendingPathComponent(file.lastPathComponent + ".z")
            let changed = Self.changed(file) ?? now
            // Файловая система округляет время.
            if let written = Self.changed(copy), changed.timeIntervalSince(written) < 0.01 { continue }
            let data = try (Data(contentsOf: file) as NSData).compressed(using: .zlib) as Data
            try data.write(to: copy, options: .atomic)
            // Записи, добавленные во время копирования, попадут в следующий раз.
            try manager.setAttributes([.modificationDate: changed], ofItemAtPath: copy.path)
            updated += 1
        }
        removeOld(now: now)
        return updated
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
