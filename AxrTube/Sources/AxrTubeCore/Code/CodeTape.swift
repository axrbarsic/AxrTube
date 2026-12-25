import AxrModels
import Foundation

/// Одна строка бегущего кода.
public struct CodeLine: Equatable, Sendable {
    public let words: [CodeWord]
}

/// Бесконечная лента кода. Куски выпадают случайно, и ни один не повторится, пока не прочитан весь код,
/// даже после перезапуска приложения.
public struct CodeTape: Sendable {
    /// Столько строк лента держит впереди курсора: полотно успевает набрать их заранее.
    public static let ahead = 90

    public private(set) var lines: [CodeLine] = []
    private let library: CodeLibrary
    private var queue: [Int] = []
    private var read: Set<UInt32>
    private let save: @Sendable (Data) -> Void

    package init(_ library: CodeLibrary, saved: SavedValue<Data>? = nil) {
        self.library = library
        nonisolated(unsafe) let saved = saved
        read = Self.marks(saved?.load() ?? Data())
        save = { saved?.save($0) }
        fill(for: 0)
    }

    public init(_ library: CodeLibrary) { self.init(library, saved: SavedValue("axr.code.read.v1")) }

    public mutating func fill(for line: Int) {
        while lines.count < line + Self.ahead, let piece = next() {
            lines.append(CodeLine(words: CodeLexer.words("// " + piece.file)))
            for (index, text) in piece.lines.enumerated() {
                let words = CodeLexer.words(text, isQuoted: piece.quoted.contains(index))
                if !words.isEmpty { lines.append(CodeLine(words: words)) }
            }
        }
    }

    private mutating func next() -> CodeLibrary.Piece? {
        if queue.isEmpty {
            queue = library.pieces.indices.filter { !read.contains(library.pieces[$0].mark) }.shuffled()
            if queue.isEmpty { (queue, read) = (Array(library.pieces.indices).shuffled(), []) }
        }
        guard let index = queue.popLast() else { return nil }
        read.insert(library.pieces[index].mark)
        save(Self.data(read))
        return library.pieces[index]
    }

    static func data(_ marks: Set<UInt32>) -> Data {
        marks.reduce(into: Data(capacity: marks.count * 4)) { data, mark in withUnsafeBytes(of: mark.littleEndian) { data.append(contentsOf: $0) } }
    }

    static func marks(_ data: Data) -> Set<UInt32> {
        let bytes = Array(data)
        return Set(stride(from: 0, to: bytes.count - bytes.count % 4, by: 4).map { at in
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[at + $1]) << UInt32($1 * 8) }
        })
    }
}
