import Foundation

/// Журнал приложения на самом iPhone: по файлу на день. Каждая строка сразу уходит в файл,
/// поэтому переживает сбой. Место ограничено, старые дни удаляются сами.
public final class Journal: @unchecked Sendable {
    public static let shared = Journal(directory: standardDirectory)

    /// На Mac идут только тесты: им общий журнал не нужен.
    private static var standardDirectory: URL? {
        #if os(iOS)
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AxrTube/Journal", isDirectory: true)
        #else
        nil
        #endif
    }

    public struct Limits: Sendable {
        public var days = 14
        public var dayBytes = 4 << 20
        /// Одинаковые строки подряд за это время складываются в одну.
        public var repeatWindow: TimeInterval = 60
        public init() {}
    }

    public let directory: URL?
    private let limits: Limits
    // Всё ниже меняется только в этой очереди.
    private let queue = DispatchQueue(label: "axrtube.journal", qos: .utility)
    private var file: (day: String, handle: FileHandle, bytes: Int)?
    private var last: JournalRecord?
    private var repeats = 0

    public init(directory: URL?, limits: Limits = Limits()) {
        (self.directory, self.limits) = (directory, limits)
    }

    public func add(_ level: JournalRecord.Level, _ area: String, _ text: String, at: Date = Date()) {
        guard directory != nil else { return }
        queue.async { [self] in take(JournalRecord(at: at, level: level, area: area, text: JournalScrubber.clean(text))) }
    }

    /// Отчёт системы о сбое или зависании: он большой, поэтому лежит отдельным файлом.
    public func attach(_ data: Data, name: String) {
        guard let directory else { return }
        queue.async {
            let folder = directory.appendingPathComponent("reports", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
        }
    }

    /// Дожидается записи всего, что уже передано.
    public func flush() { queue.sync { writeRepeats() } }

    /// Файлы журнала и отчётов, новые первыми.
    public func files() -> [URL] {
        flush()
        guard let directory else { return [] }
        let all = [directory, directory.appendingPathComponent("reports")].flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? []
        }
        return all.filter { ["jsonl", "json"].contains($0.pathExtension) }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Последние записи, новые первыми.
    public func recent(_ count: Int, where isWanted: (JournalRecord) -> Bool = { _ in true }) -> [JournalRecord] {
        var found: [JournalRecord] = []
        for url in files() where url.pathExtension == "jsonl" && found.count < count {
            guard let data = try? Data(contentsOf: url) else { continue }
            found += JournalRecord.read(data).reversed().filter(isWanted).prefix(count - found.count)
        }
        return found
    }

    public func clear() {
        queue.sync {
            try? file?.handle.close()
            (file, last, repeats) = (nil, nil, 0)
            if let directory { try? FileManager.default.removeItem(at: directory) }
        }
    }

    // MARK: - Запись

    private func take(_ record: JournalRecord) {
        if let last, last.level == record.level, last.area == record.area, last.text == record.text,
           record.at.timeIntervalSince(last.at) < limits.repeatWindow {
            repeats += 1
            return
        }
        writeRepeats()
        last = record
        write(record)
    }

    private func writeRepeats() {
        guard repeats > 0, let last else { return }
        write(JournalRecord(at: last.at, level: last.level, area: last.area, text: last.text, times: repeats))
        repeats = 0
    }

    private func write(_ record: JournalRecord) {
        guard let data = record.line(), let bytes = open(Self.day(record.at)) else { return }
        // Под конец дневного запаса место остаётся только ошибкам.
        guard bytes + data.count <= (record.level == .notice ? limits.dayBytes * 3 / 4 : limits.dayBytes) else { return }
        guard (try? file?.handle.write(contentsOf: data)) != nil else { file = nil; return }
        file?.bytes += data.count
    }

    /// Сколько уже записано в файл этого дня.
    private func open(_ day: String) -> Int? {
        if let file, file.day == day { return file.bytes }
        guard let directory else { return nil }
        try? file?.handle.close()
        file = nil
        let url = directory.appendingPathComponent(day + ".jsonl"), files = FileManager.default
        try? files.createDirectory(at: directory, withIntermediateDirectories: true)
        removeOld()
        if !files.fileExists(atPath: url.path) { files.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url), let end = try? handle.seekToEnd() else { return nil }
        // Сбой мог оборвать строку на середине: новая не должна к ней прилипнуть.
        if end > 0 { try? handle.write(contentsOf: Data("\n".utf8)) }
        file = (day, handle, Int(end))
        return Int(end)
    }

    private func removeOld() {
        guard let directory else { return }
        let files = FileManager.default, oldest = Date().addingTimeInterval(-Double(limits.days) * 86_400)
        for folder in [directory, directory.appendingPathComponent("reports")] {
            for url in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
                if values?.isDirectory == false, let changed = values?.contentModificationDate, changed < oldest { try? files.removeItem(at: url) }
            }
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }
}
