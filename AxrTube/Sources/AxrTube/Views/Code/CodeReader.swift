import Foundation
import Observation
import AxrTubeCore

/// Ведёт курсор по коду, как глаз: короткое слово пробегает, на длинном и в конце строки задерживается.
@MainActor @Observable
final class CodeReader {
    private(set) var tape: CodeTape?
    private(set) var line = 0
    private(set) var word = 0
    /// Кода в приложении нет: вид не показывается.
    private(set) var isMissing = false

    private static let library = Task.detached(priority: .userInitiated) { CodeLibrary.bundled() }

    /// Место курсора общее для полосы и сцены на весь экран.
    static let shared = CodeReader()

    func prepare() async {
        guard tape == nil, !isMissing else { return }
        guard let library = await Self.library.value else { isMissing = true; return }
        let tape = await Task.detached(priority: .userInitiated) { CodeTape(library) }.value
        if self.tape == nil { start(tape) }
    }

    func start(_ tape: CodeTape) { (self.tape, line, word) = (tape, 0, 0) }

    /// Читает, пока задачу не отменят. На паузе ролика её не запускают.
    func read() async {
        await prepare()
        while !Task.isCancelled, let pause = pause {
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled else { return }
            step()
        }
    }

    /// Сколько курсор стоит на нынешнем слове.
    var pause: Double? {
        guard let words = tape?.lines[safe: line]?.words, let now = words[safe: word] else { return nil }
        return 0.055 + 0.011 * Double(now.length) + (word == words.count - 1 ? 0.09 : 0)
    }

    func step() {
        guard let count = tape?.lines[safe: line]?.words.count else { return }
        if word + 1 < count { word += 1; return }
        (line, word) = (line + 1, 0)
        if let tape, tape.lines.count < line + CodeTape.ahead { self.tape?.fill(for: line + 30) }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
