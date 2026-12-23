import Foundation

/// Сведения о роликах, которые пригодятся и после перезапуска. Адреса потока и
/// отметок просмотра сюда не пишутся: первые привязаны к сети, вторые ко входу.
package final class VideoDiskCache: @unchecked Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case next = "nextInfo"
        case endCards
        case segments = "sponsorSegments"
    }

    let folder: URL
    private let limit: Int
    private let queue = DispatchQueue(label: "axrtube.video-cache", qos: .utility)
    /// Сколько занято. Папка измеряется один раз, дальше прибавляется записанное:
    /// полный обход на каждую запись заметно грузил процессор.
    private var used: Int?

    package init(folder: URL = .cachesDirectory.appending(path: "st-video-cache"), limit: Int = 20 << 20) {
        (self.folder, self.limit) = (folder, limit)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    package func load<Value: Decodable>(_: Value.Type, _ id: String, _ kind: Kind) -> Value? {
        guard let data = try? Data(contentsOf: file(id, kind)) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    package func save(_ value: some Encodable, _ id: String, _ kind: Kind) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let file = file(id, kind)
        queue.async { [self] in
            let before = used ?? size(of: files())
            guard (try? data.write(to: file, options: .atomic)) != nil else { return }
            used = before + data.count
            if before + data.count > limit { trim() }
        }
    }

    /// Возвращается, только когда файлов уже нет: после выхода из аккаунта их нельзя прочитать.
    package func removeAll() {
        queue.sync {
            for file in files() { try? FileManager.default.removeItem(at: file) }
            used = 0
        }
    }

    /// Дождаться начатых записей. Нужно тестам.
    func finishWriting() {
        queue.sync {}
    }

    func file(_ id: String, _ kind: Kind) -> URL {
        // Номер ролика приходит из ссылок: «../» в нём не должен увести из папки.
        let name = id.replacing("/", with: "_").replacing("..", with: "_")
        return folder.appending(path: "\(name)-\(kind.rawValue).json")
    }

    /// Стирает самые старые файлы, пока не освободится десятая часть.
    private func trim() {
        func date(_ file: URL) -> Date {
            (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        let files = files().map { (file: $0, date: date($0), size: size(of: [$0])) }.sorted { $0.date < $1.date }
        var total = files.reduce(0) { $0 + $1.size }
        for old in files where total > limit - limit / 10 {
            if (try? FileManager.default.removeItem(at: old.file)) != nil { total -= old.size }
        }
        used = total
    }

    private func files() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        )) ?? []
    }

    private func size(of files: [URL]) -> Int {
        files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }
}
