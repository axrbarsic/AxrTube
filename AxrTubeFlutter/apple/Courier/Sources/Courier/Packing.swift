import Compression
import Foundation

/// Сжатие на ходу. Фото, видео и архивы уже сжаты, поэтому жмём только то, что от этого заметно уменьшается.
/// Вид сжатия — обычный deflate, его понимают все системы.
struct Packing {
    private static let packed: Set = [
        "jpg", "jpeg", "heic", "heif", "png", "gif", "webp", "avif", "mp4", "mov", "m4v", "mkv", "avi", "webm", "ts", "mp3", "m4a", "aac",
        "flac", "ogg", "opus", "zip", "7z", "rar", "gz", "xz", "bz2", "zst", "dmg", "pkg", "apk", "ipa", "docx", "xlsx", "pptx", "epub", "aar",
    ]
    private static let least = 256

    private var isWorth: Bool

    init(_ item: Item) { isWorth = item.size >= Self.least && !Self.packed.contains((item.path as NSString).pathExtension.lowercased()) }

    /// `nil` — слать как есть. Не ужалось хотя бы на шестую часть — остаток файла больше не пробуем.
    mutating func pack(_ data: Data) -> Data? {
        guard isWorth else { return nil }
        let room = data.count * 5 / 6
        let small = Self.run(data, room: room, compression_encode_buffer)
        if small == nil { isWorth = false }
        return small
    }

    static func unpack(_ data: Data) -> Data? {
        guard data.count > 4 else { return nil }
        let size = data.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard size > 0, size <= Line.piece else { return nil }
        // Один лишний байт: длиннее обещанного — значит, испорчено.
        guard let whole = run(Data(data.dropFirst(4)), room: size + 1, compression_decode_buffer), whole.count == size else { return nil }
        return whole
    }

    private typealias Tool = (
        UnsafeMutablePointer<UInt8>, Int, UnsafePointer<UInt8>, Int, UnsafeMutableRawPointer?, compression_algorithm
    ) -> Int

    private static func run(_ data: Data, room: Int, _ tool: Tool) -> Data? {
        var out = Data(count: room)
        let size = out.withUnsafeMutableBytes { to in
            data.withUnsafeBytes { from in
                tool(to.bindMemory(to: UInt8.self).baseAddress!, room, from.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        return size == 0 ? nil : out.prefix(size)
    }
}
