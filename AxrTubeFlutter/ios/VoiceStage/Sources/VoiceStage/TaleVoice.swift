#if os(iOS)
import Foundation
import VoiceScript
@_exported import TaleFilm

/// Читает текст вслух в файл: фраза за фразой, с паузами между ними.
public final class TaleVoice: @unchecked Sendable {
    /// Начало фразы, её длина и тишина внутри, миллисекунды.
    public struct Said: Sendable {
        public let at, length: Int
        public let gaps: [Int]
        /// Сколько байт теперь в файле.
        public let end: Int
    }

    /// Всё, что ниже, трогает только эта очередь.
    private let work = DispatchQueue(label: "axr.tale", qos: .userInitiated)
    private var voice: Voice?
    private var file: FileHandle?
    private var count = 0

    public init() {}

    /// Частота звука; `nil` — голос не открылся. От прежнего файла остаётся `from` байт, дальше дописываем.
    public func open(folder: String, speaker: Int, sound: URL, from: Int) async -> Int? {
        await withCheckedContinuation { answer in
            work.async {
                self.finish()
                if from == 0 { FileManager.default.createFile(atPath: sound.path, contents: nil) }
                self.voice = Voice(folder: folder, speaker: speaker)
                self.file = try? FileHandle(forWritingTo: sound)
                self.count = from / 2
                do {
                    try self.file?.truncate(atOffset: UInt64(from))
                    try self.file?.seekToEnd()
                } catch {
                    self.file = nil
                }
                guard let voice = self.voice, self.file != nil else { return answer.resume(returning: nil) }
                answer.resume(returning: voice.rate)
            }
        }
    }

    /// `pause` — сколько молчать после фразы. Пустой текст — только пауза.
    public func say(_ text: String, language: String, speed: Double, steps: Int, pause: Int, speaker: Int? = nil) async -> Said? {
        await withCheckedContinuation { answer in
            work.async {
                guard let voice = self.voice, let file = self.file else { return answer.resume(returning: nil) }
                let sound = text.isEmpty ? [] : autoreleasepool { voice.say(text, speed: speed, steps: steps, language: language, speaker: speaker) }
                let at = self.count * 1000 / voice.rate, silence = [Int16](repeating: 0, count: voice.rate * pause / 1000)
                do {
                    for part in [sound, silence] { try file.write(contentsOf: part.withUnsafeBytes { Data($0) }) }
                } catch {
                    return answer.resume(returning: nil)
                }
                self.count += sound.count + silence.count
                answer.resume(returning: Said(
                    at: at, length: sound.count * 1000 / voice.rate, gaps: Script.gaps(sound, rate: voice.rate), end: self.count * 2
                ))
            }
        }
    }

    /// Файл дописан, память возвращена.
    public func close() async {
        await withCheckedContinuation { answer in
            work.async {
                self.finish()
                answer.resume()
            }
        }
    }

    private func finish() {
        try? file?.close()
        (file, voice) = (nil, nil)
    }
}
#endif
