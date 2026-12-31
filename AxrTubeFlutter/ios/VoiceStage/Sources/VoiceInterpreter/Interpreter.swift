import AxrInterpreter
import Foundation

/// Перевод на русский самим iPhone: TinyTranslate, модели лежат в папке. Держит открытым один язык, пока он нужен.
public final class Interpreter: @unchecked Sendable {
    /// Всё, что ниже, трогает только эта очередь.
    private let work = DispatchQueue(label: "axr.interpreter", qos: .userInitiated)
    private var engine: UnsafeMutableRawPointer?
    private var opened = ""

    public init() {}

    /// `nil` — перевести не вышло.
    public func translate(folder: String, language: String, texts: [String]) async -> [String]? {
        await withCheckedContinuation { answer in
            work.async { answer.resume(returning: self.open(folder, language) ? texts.map(self.say) : nil) }
        }
    }

    /// Больше не нужен: возвращает память.
    public func rest() { work.async { self.close() } }

    private func open(_ folder: String, _ language: String) -> Bool {
        if opened == language, engine != nil { return true }
        close()
        engine = axr_interpreter_open(folder, language)
        opened = language
        return engine != nil
    }

    private func say(_ text: String) -> String {
        guard let answer = axr_interpreter_say(engine, text) else { return "" }
        defer { axr_interpreter_forget(answer) }
        return String(cString: answer)
    }

    private func close() {
        if let engine { axr_interpreter_close(engine) }
        engine = nil
    }

    deinit { close() }
}
