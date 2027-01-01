#if os(iOS)
import AVFoundation
import VoiceScript

/// Читает перевод вслух, фразу за фразой, и проигрывает сохранённые записи.
@MainActor
public final class Reciter {
    /// Модель трогает только эта очередь.
    private final class Room: @unchecked Sendable {
        private let work = DispatchQueue(label: "axr.reciter", qos: .userInitiated)
        private var voice: Voice?
        private var folder = ""

        func say(_ text: String, language: String, folder: String, speaker: Int) async -> Data? {
            await withCheckedContinuation { answer in
                work.async {
                    if self.folder != folder || self.voice == nil { (self.voice, self.folder) = (Voice(folder: folder, speaker: speaker), folder) }
                    guard let voice = self.voice else { return answer.resume(returning: nil) }
                    let sound = autoreleasepool { voice.say(text, speed: 1.05, steps: 5, language: language, speaker: speaker) }
                    answer.resume(returning: sound.isEmpty ? nil : Wave.file(sound, rate: voice.rate))
                }
            }
        }

        func forget() { work.async { self.voice = nil } }
    }

    private let room = Room()
    private var player: AVAudioPlayer?
    private var turn = 0

    public init() {}

    /// `true`, если договорили до конца. `speaker` — который из десяти голосов.
    public func say(_ text: String, language: String, folder: String, speaker: Int) async -> Bool {
        let mine = turn
        guard let sound = await room.say(text, language: language, folder: folder, speaker: speaker), mine == turn else { return false }
        return await sing(try? AVAudioPlayer(data: sound), mine)
    }

    /// Сохранённая запись голоса.
    public func play(_ path: String) async -> Bool { await sing(try? AVAudioPlayer(contentsOf: URL(filePath: path)), turn) }

    private func sing(_ player: AVAudioPlayer?, _ mine: Int) async -> Bool {
        guard let player, (try? SoundSetup.speak()) != nil, player.play() else { return false }
        self.player = player
        // Звонок мог остановить звук: дольше самой фразы не ждём.
        let most = ProcessInfo.processInfo.systemUptime + player.duration + 1.5
        while mine == turn, player.isPlaying, ProcessInfo.processInfo.systemUptime < most { try? await Task.sleep(for: .milliseconds(20)) }
        player.stop()
        if self.player === player { self.player = nil }
        return mine == turn
    }

    public func hush() {
        turn += 1
        player?.stop()
    }

    /// Модель занимает сотни мегабайт: без нужды не держим.
    public func rest() {
        hush()
        room.forget()
    }
}
#endif
