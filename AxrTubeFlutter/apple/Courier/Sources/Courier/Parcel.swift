import Foundation

/// Посылка, какой её видит человек.
public struct Parcel: Codable, Equatable, Sendable, Identifiable {
    public enum Stage: String, Codable, Sendable {
        /// Ждём, пока то устройство появится рядом.
        case waiting
        /// На том устройстве ещё не разрешили.
        case asking
        case moving, done
        /// Само дальше не пойдёт: причина в `problem`.
        case stuck
    }

    public let id: String
    public let isMine: Bool
    public let peer: String
    public var peerName: String
    public var title: String
    public var files = 0
    public var size: Int64 = 0
    public var done: Int64 = 0
    public var stage = Stage.waiting
    public var problem: String?
    /// Где лежит принятое.
    public var places: [String] = []
    public var at = Date()

    /// Что отправляем: закладки находят файл, даже если его переименовали.
    var marks: [Data]?
    /// Копия, сделанная ради отправки: после неё не нужна.
    var isCopy: Bool?
    /// По Bluetooth такое шло бы слишком долго.
    var isBig: Bool?
}

public struct Peer: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
}

/// Всё, что должно пережить перезапуск.
struct Ledger: Codable {
    var me = UUID().uuidString
    var parcels: [Parcel] = []
    /// Пропуска, которые выдали мы, и которые выдали нам.
    var given: [String: String] = [:], held: [String: String] = [:]
    /// Принятое целиком: отправитель мог не услышать, что всё дошло.
    var received: [String] = []

    static let remembered = 100

    static func load(_ file: URL) -> Ledger {
        guard let data = try? Data(contentsOf: file), var ledger = try? JSONDecoder().decode(Ledger.self, from: data) else { return Ledger() }
        for index in ledger.parcels.indices where [.moving, .asking].contains(ledger.parcels[index].stage) { ledger.parcels[index].stage = .waiting }
        return ledger
    }

    func save(_ file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: file, options: .atomic)
    }

    mutating func trim() {
        received = Array(received.suffix(Self.remembered * 5))
        let over = parcels.filter { $0.stage == .done }.sorted { $0.at > $1.at }.dropFirst(Self.remembered).map(\.id)
        parcels.removeAll { over.contains($0.id) }
    }
}

/// Закладка на выбранное. Право читать чужой файл на iPhone живёт, пока её держат.
enum Marks {
    static func make(_ url: URL) throws -> Data {
        let isForeign = url.startAccessingSecurityScopedResource()
        defer { if isForeign { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData()
    }

    static func open(_ marks: [Data]) throws -> [URL] {
        try marks.map {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &isStale) else {
                throw Trouble("Исходного файла больше нет", isFinal: true)
            }
            _ = url.startAccessingSecurityScopedResource()
            return url
        }
    }
}
