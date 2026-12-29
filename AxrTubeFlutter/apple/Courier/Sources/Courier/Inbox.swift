import CryptoKit
import Foundation

/// Чего не хватает: номер файла в списке, сколько его уже есть и отпечаток этой части.
struct Need: Codable, Equatable, Sendable {
    let index: Int
    let from: Int64
    let print: String
}

/// Недополученная посылка на диске. Память ей не нужна: что готово, видно по самим файлам, поэтому обрыв, вылет и
/// перезагрузка ничего не портят. В папку человека всё попадает только целым.
final class Inbox {
    private struct Note: Codable {
        /// Уже переехало в папку человека: имя внутри посылки и готовое имя.
        var placed: [String: String] = [:]
    }

    let cargo: Cargo
    private let folder: URL, target: URL
    private var tree: URL { folder.appending(path: "tree") }
    private var parts: URL { folder.appending(path: "parts") }
    private var noteFile: URL { folder.appending(path: "note.json") }
    private var note = Note()

    private var open: (item: Item, file: FileHandle, print: SHA256, at: Int64)?

    init(_ cargo: Cargo, in inbox: URL, target: URL) throws {
        (self.cargo, self.target) = (cargo, target)
        folder = inbox.appending(path: cargo.id)
        for place in [tree, parts] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        if let data = try? Data(contentsOf: noteFile), let old = try? JSONDecoder().decode(Note.self, from: data) { note = old }
        sweep()
    }

    /// Недокачанное от файлов, которые с тех пор изменились.
    private func sweep() {
        let marks = Set(cargo.items.map(\.mark))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: parts.path)) ?? [] where !marks.contains(name) {
            try? FileManager.default.removeItem(at: parts.appending(path: name))
        }
    }

    private func part(_ item: Item) -> URL { parts.appending(path: item.mark) }

    private func size(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func isReady(_ item: Item) -> Bool {
        if note.placed[item.root] != nil { return true }
        guard let about = try? FileManager.default.attributesOfItem(atPath: tree.appending(path: item.path).path),
              (about[.size] as? NSNumber)?.int64Value == item.size, let date = about[.modificationDate] as? Date
        else { return false }
        return abs(Int64((date.timeIntervalSince1970 * 1000).rounded()) - item.time) <= 1
    }

    /// Сколько байт уже здесь.
    func ready() -> Int64 { cargo.items.reduce(0) { $0 + (isReady($1) ? $1.size : min($1.size, size(part($1)))) } }

    func needs() throws -> [Need] {
        try cargo.items.enumerated().compactMap { index, item in
            if isReady(item) { return nil }
            let have = size(part(item))
            guard have > 0, have <= item.size else {
                try? FileManager.default.removeItem(at: part(item))
                return Need(index: index, from: 0, print: "")
            }
            return Need(index: index, from: have, print: try Prints.of(part(item), upTo: have).text)
        }
    }

    func begin(_ index: Int, from: Int64) throws {
        guard cargo.items.indices.contains(index), open == nil else { throw Self.garbled }
        let item = cargo.items[index], place = part(item)
        if !FileManager.default.fileExists(atPath: place.path) { FileManager.default.createFile(atPath: place.path, contents: nil) }
        guard from == 0 || from == size(place) else { throw Self.garbled }
        let print = from == 0 ? SHA256() : try Prints.of(place, upTo: from)
        let file = try FileHandle(forWritingTo: place)
        try file.truncate(atOffset: UInt64(from))
        try file.seekToEnd()
        open = (item, file, print, from)
    }

    func add(_ data: Data) throws {
        guard let now = open, now.at + Int64(data.count) <= now.item.size else { throw Self.garbled }
        do { try now.file.write(contentsOf: data) } catch { throw Self.words(error) }
        open!.print.update(data: data)
        open!.at += Int64(data.count)
    }

    /// Файл дошёл. Отпечаток не совпал — начнём его заново.
    func end(_ print: String) throws {
        guard let now = open else { throw Self.garbled }
        try close()
        let place = part(now.item)
        guard now.at == now.item.size, now.print.text == print else { return try FileManager.default.removeItem(at: place) }
        let ready = tree.appending(path: now.item.path)
        try FileManager.default.createDirectory(at: ready.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: ready)
        try FileManager.default.setAttributes([
            .modificationDate: Date(timeIntervalSince1970: Double(now.item.time) / 1000),
            .posixPermissions: now.item.isProgram == true ? 0o755 : 0o644,
        ], ofItemAtPath: place.path)
        try FileManager.default.moveItem(at: place, to: ready)
    }

    /// Оборвалось: написанное остаётся, с этого места и продолжим.
    func close() throws {
        try open?.file.close()
        open = nil
    }

    /// Всё на месте: переносим к человеку. Ничего чужого не затираем.
    func deliver() throws -> [URL] {
        for path in cargo.folders where note.placed[String(path.prefix { $0 != "/" })] == nil {
            try FileManager.default.createDirectory(at: tree.appending(path: path), withIntermediateDirectories: true)
        }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for root in cargo.roots where note.placed[root] == nil {
            let place = Names.free(root, in: target)
            do { try FileManager.default.moveItem(at: tree.appending(path: root), to: place) } catch { throw Self.words(error) }
            // С датой исходника система прятала бы только что принятое в глубине «Недавних».
            if !place.hasDirectoryPath, (try? place.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: place.path)
            }
            note.placed[root] = place.lastPathComponent
            try JSONEncoder().encode(note).write(to: noteFile, options: .atomic)
        }
        try? FileManager.default.removeItem(at: folder)
        return cargo.roots.compactMap { note.placed[$0].map { target.appending(path: $0) } }
    }

    static func discard(_ id: String, in inbox: URL) {
        guard UUID(uuidString: id) != nil else { return }
        try? FileManager.default.removeItem(at: inbox.appending(path: id))
    }

    private static let garbled = Trouble("Данные пришли не по порядку")

    static func words(_ error: any Error) -> Trouble {
        let code = (error as NSError).code, isFull = [NSFileWriteOutOfSpaceError, Int(ENOSPC)].contains(code)
        return isFull ? Trouble("Кончилось место на принимающем устройстве", isFinal: true)
            : Trouble("Не записывается: \(error.localizedDescription)", isFinal: true)
    }
}

enum Prints {
    /// Отпечаток начала файла.
    static func of(_ url: URL, upTo end: Int64) throws -> SHA256 {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var print = SHA256(), left = end
        while left > 0 {
            try autoreleasepool {
                guard let data = try file.read(upToCount: Int(min(left, 4 << 20))), !data.isEmpty else { throw Trouble.lost }
                print.update(data: data)
                left -= Int64(data.count)
            }
        }
        return print
    }
}

extension SHA256 {
    var text: String { finalize().map { String(format: "%02x", $0) }.joined() }
}
