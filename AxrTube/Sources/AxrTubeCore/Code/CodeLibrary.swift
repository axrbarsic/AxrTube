import Foundation

/// Собственный код приложения, разрезанный на законченные куски. Архив кладёт в приложение `Tools/pack_code.py`.
public struct CodeLibrary: Sendable {
    public struct Piece: Sendable, Equatable {
        public let file: String
        public let lines: [String]
        /// Какие строки лежат внутри текста в тройных кавычках.
        let quoted: Set<Int>
        /// Отпечаток не зависит от версии приложения: прочитанное не повторится и после обновления.
        public let mark: UInt32
    }

    /// Файл в архиве начинается этим знаком и своим именем.
    static let divider: Character = "\u{1}"
    private static let shortest = 6, longest = 26

    public let pieces: [Piece]

    public static func bundled(in bundle: Bundle = .main) -> CodeLibrary? {
        guard let url = bundle.url(forResource: "AxrCode", withExtension: "z"), let packed = try? Data(contentsOf: url),
              let data = try? (packed as NSData).decompressed(using: .zlib) as Data else { return nil }
        let library = CodeLibrary(String(decoding: data, as: UTF8.self))
        return library.pieces.isEmpty ? nil : library
    }

    public init(_ text: String) {
        var seen: Set<UInt32> = []
        pieces = text.split(separator: Self.divider).flatMap { file -> [Piece] in
            let lines = file.split(separator: "\n", omittingEmptySubsequences: false)
            return Self.cut(lines.dropFirst(), file: String(lines.first ?? ""))
        }.filter { seen.insert($0.mark).inserted }
    }

    /// Режет по пустым строкам: так кусок кончается вместе с мыслью.
    private static func cut(_ lines: ArraySlice<Substring>, file: String) -> [Piece] {
        var pieces: [Piece] = [], kept: [String] = [], quoted: Set<Int> = [], isQuoted = false
        func flush() {
            defer { (kept, quoted) = ([], []) }
            // Одни `import` и обрывки читать неинтересно.
            guard kept.count >= shortest, kept.contains(where: { $0.contains("{") || $0.contains("=") }) else { return }
            let indent = kept.map { $0.prefix { $0 == " " }.count }.min() ?? 0
            let shown = kept.map { String($0.dropFirst(indent)) }
            pieces.append(Piece(file: file, lines: shown, quoted: quoted, mark: mark(shown)))
        }
        for line in lines {
            if line.allSatisfy(\.isWhitespace) {
                if kept.count >= shortest { flush() }
                continue
            }
            if line.hasPrefix("import ") || line.hasPrefix("@testable") || line.hasPrefix("#if os") || line.hasPrefix("#endif") { continue }
            if kept.count >= longest { flush() }
            let turns = line.components(separatedBy: "\"\"\"").count - 1
            if isQuoted, turns == 0 { quoted.insert(kept.count) }
            if !turns.isMultiple(of: 2) { isQuoted.toggle() }
            kept.append(String(line))
        }
        flush()
        return pieces
    }

    private static func mark(_ lines: [String]) -> UInt32 {
        lines.joined(separator: "\n").utf8.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
}
