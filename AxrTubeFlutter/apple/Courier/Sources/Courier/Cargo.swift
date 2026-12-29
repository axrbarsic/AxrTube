import CryptoKit
import Foundation

/// Один файл посылки. Путь считается от того, что выбрал человек: «Отпуск/день 1/море.jpg».
struct Item: Codable, Equatable, Sendable {
    let path: String
    let size: Int64
    /// Когда меняли, в миллисекундах: другой размер или время значат другой файл.
    let time: Int64
    var isProgram: Bool?

    /// Под этим именем лежит недокачанное.
    var mark: String {
        SHA256.hash(data: Data("\(path)\n\(size)\n\(time)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    var root: String { String(path.prefix { $0 != "/" }) }
}

/// Полный список того, что в посылке. Отправитель составляет его перед каждой попыткой заново.
struct Cargo: Codable, Sendable {
    var id: String
    var title: String
    var items: [Item]
    /// Все папки, в том числе пустые.
    var folders: [String]

    var size: Int64 { items.reduce(0) { $0 + $1.size } }
    var roots: [String] { Array(Set(items.map(\.root) + folders.map { String($0.prefix { $0 != "/" }) })).sorted() }

    /// Чужому списку не верим: путь не должен вывести за пределы посылки.
    var isSafe: Bool {
        UUID(uuidString: id) != nil && Set(items.map(\.path)).count == items.count
            && items.allSatisfy { Self.isSafe($0.path) && $0.size >= 0 } && folders.allSatisfy(Self.isSafe)
    }

    static func isSafe(_ path: String) -> Bool {
        !path.isEmpty && path.utf8.count < 4000 && !path.contains("\0")
            && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
                !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255
            }
    }
}

/// Выбранные файлы и папки на этом устройстве.
struct Source: Sendable {
    let cargo: Cargo
    private let places: [String: URL]

    /// Служебное, что системы кладут в папки сами.
    private static let litter: Set = [".DS_Store", ".localized", "Thumbs.db", "desktop.ini"]

    init(id: String, _ chosen: [URL]) throws {
        var places: [String: URL] = [:], items: [Item] = [], folders: [String] = []
        for url in chosen {
            let name = Self.free(url.lastPathComponent, among: places)
            places[name] = url
            try Self.look(url, name, &items, &folders)
        }
        self.places = places
        let title = chosen.count == 1 ? chosen[0].lastPathComponent : "\(chosen.first?.lastPathComponent ?? "") и ещё \(chosen.count - 1)"
        cargo = Cargo(id: id, title: title, items: items, folders: folders)
    }

    func place(of item: Item) -> URL {
        let root = places[item.root]!, rest = item.path.dropFirst(item.root.count + 1)
        return rest.isEmpty ? root : root.appending(path: String(rest))
    }

    /// Два файла с одним именем из разных папок.
    private static func free(_ name: String, among taken: [String: URL]) -> String {
        guard taken[name] != nil else { return name }
        return (2...).lazy.map { Names.numbered(name, $0) }.first { taken[$0] == nil }!
    }

    private static let facts: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey, .isExecutableKey,
    ]

    private static func look(_ url: URL, _ path: String, _ items: inout [Item], _ folders: inout [String]) throws {
        var url = url
        url.removeAllCachedResourceValues()
        let about = try url.resourceValues(forKeys: facts)
        if about.isDirectory == true {
            folders.append(path)
            // Чужая ссылка увела бы из выбранной папки, поэтому внутри них ходим только по настоящим файлам.
            for inner in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(facts))
            where !litter.contains(inner.lastPathComponent) {
                try look(inner, "\(path)/\(inner.lastPathComponent)", &items, &folders)
            }
        } else if about.isRegularFile == true {
            let time = Int64((about.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000)
            items.append(Item(path: path, size: Int64(about.fileSize ?? 0), time: time, isProgram: about.isExecutable == true ? true : nil))
        }
    }
}

enum Names {
    /// «Отчёт.pdf» → «Отчёт 2.pdf».
    static func numbered(_ name: String, _ number: Int) -> String {
        let end = (name as NSString).pathExtension, base = (name as NSString).deletingPathExtension
        return end.isEmpty || base.isEmpty ? "\(name) \(number)" : "\(base) \(number).\(end)"
    }

    static func free(_ name: String, in folder: URL) -> URL {
        let first = folder.appending(path: name)
        guard FileManager.default.fileExists(atPath: first.path) else { return first }
        return (2...).lazy.map { folder.appending(path: numbered(name, $0)) }.first { !FileManager.default.fileExists(atPath: $0.path) }!
    }
}
