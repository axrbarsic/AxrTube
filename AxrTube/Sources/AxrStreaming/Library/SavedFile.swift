import AVFoundation
import Foundation

/// Готовый файл в библиотеке. Путь хранится от корня контейнера: его адрес
/// меняется при каждой установке приложения.
public struct SavedFile: Codable, Equatable, Sendable {
    public let path: [String]
    public let kind: OfflineMediaKind
}

/// Папка готовых файлов библиотеки. Ничего не знает о списке роликов.
public struct SavedFileStore: Sendable {
    package let container: URL
    static let folder = ["Library", "Application Support", "AxrSavedFiles"]

    public init(container: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)) {
        self.container = container
    }

    package enum Failure: Error { case notPlayable, copyMismatch, outsideContainer }

    /// `nil`, если файла нет или путь ведёт за пределы контейнера.
    public func url(_ file: SavedFile) -> URL? {
        guard let url = location(file.path), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Копирует файл в библиотеку. Исходный остаётся на месте: удаляет его
    /// вызывающий, когда запись о ролике уже сохранена.
    func adopt(_ source: URL, videoID: String, kind: OfflineMediaKind) async throws -> SavedFile {
        guard await Self.isPlayable(source) else { throw Failure.notPlayable }
        if source.pathExtension.lowercased() == "movpkg", let path = relativePath(of: source) {
            return SavedFile(path: path, kind: kind) // пакет системы открывается только на своём месте
        }
        let name = "\(StreamSegmentCache.safe(videoID)).\(kind.rawValue).\(source.pathExtension.lowercased())"
        let file = SavedFile(path: Self.folder + [name], kind: kind)
        guard let target = location(file.path) else { throw Failure.outsideContainer }
        let fm = FileManager.default
        try prepareFolder()
        let staged = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)-\(name)")
        defer { try? fm.removeItem(at: staged) }
        try fm.copyItem(at: source, to: staged)
        guard Self.size(source) > 0, Self.size(source) == Self.size(staged) else { throw Failure.copyMismatch }
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: staged, to: target)
        return file
    }

    package func remove(_ file: SavedFile) {
        guard let url = location(file.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    package func bytes(_ file: SavedFile) -> Int64 { url(file).map(Self.size) ?? 0 }

    package func location(_ path: [String]) -> URL? {
        guard !path.isEmpty, path.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") }) else { return nil }
        let url = path.reduce(container) { $0.appendingPathComponent($1) }
        // Подменённая ссылкой папка не должна увести за контейнер.
        return relativePath(of: url) == path ? url : nil
    }

    func relativePath(of url: URL) -> [String]? {
        let root = Self.real(container), full = Self.real(url)
        guard full.count > root.count, full.starts(with: root) else { return nil }
        return Array(full.dropFirst(root.count))
    }

    /// Настоящий путь, в том числе для ещё не созданного файла. Foundation убирает
    /// `/private` только у существующих адресов, и сравнение `/var` с `/private/var` врало.
    private static func real(_ url: URL) -> [String] {
        var existing = url.standardizedFileURL, rest: [String] = []
        while existing.path != "/" {
            if let path = realpath(existing.path, nil) {
                defer { free(path) }
                return URL(fileURLWithPath: String(cString: path)).pathComponents + rest
            }
            rest.insert(existing.lastPathComponent, at: 0)
            existing.deleteLastPathComponent()
        }
        return ["/"] + rest
    }

    private func prepareFolder() throws {
        guard var folder = location(Self.folder) else { throw Failure.outsideContainer }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    static func isPlayable(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let playable = try? await asset.load(.isPlayable), playable,
              let tracks = try? await asset.load(.tracks) else { return false }
        return !tracks.isEmpty || url.pathExtension.lowercased() == "movpkg"
    }

    package static func size(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isRegularFile == true { return Int64(values.fileSize ?? 0) }
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        return files.reduce(Int64(0)) { sum, item in
            sum + Int64(((item as? URL).flatMap { try? $0.resourceValues(forKeys: keys) })?.fileSize ?? 0)
        }
    }
}
