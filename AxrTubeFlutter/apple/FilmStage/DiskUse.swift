import Foundation

/// Сколько места приложение занимает на самом деле. Фильмы лежат с дырками на месте стёртого,
/// поэтому считаем занятое на диске, а не длину файлов.
public enum DiskUse {
    /// Может занять десятые доли секунды: звать не из главного потока.
    public static func of(_ place: URL) -> Int {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: place, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var sum = 0
        for case let file as URL in files {
            guard let about = try? file.resourceValues(forKeys: keys), about.isRegularFile == true else { continue }
            sum += about.totalFileAllocatedSize ?? 0
        }
        return sum
    }

    public static func measure(films: URL, answer: @escaping @MainActor ([String: Int]) -> Void) {
        let home = URL(fileURLWithPath: NSHomeDirectory()), program = Bundle.main.bundleURL
        Task.detached(priority: .utility) {
            let about = ["total": of(home) + of(program), "films": of(films)]
            await answer(about)
        }
    }
}
