import AVFoundation
import UIKit

/// iPhone озвучивает ролик для телевизора. Свёрнутое приложение живёт, только пока звучит, поэтому играет тишину
/// поверх чужого звука: ничьё воспроизведение она не прерывает.
@MainActor
final class SleepHold {
    private var engine: AVAudioEngine?
    private var watch: (any NSObjectProtocol)?

    func set(_ isNeeded: Bool) throws {
        guard isNeeded else { return leave() }
        if engine?.isRunning == true { return }
        leave()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: .mixWithOthers)
        try session.setActive(true)
        let engine = AVAudioEngine(), silence = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
              let empty = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100) else { return }
        empty.frameLength = empty.frameCapacity
        engine.attach(silence)
        engine.connect(silence, to: engine.mainMixerNode, format: format)
        try engine.start()
        silence.scheduleBuffer(empty, at: nil, options: .loops)
        silence.play()
        self.engine = engine
        // Звонок кончился — продолжаем.
        watch = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] news in
            let kind = news.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard kind == AVAudioSession.InterruptionType.ended.rawValue else { return }
            MainActor.assumeIsolated {
                guard let self, self.engine != nil else { return }
                self.engine?.stop()
                do { try self.set(true) } catch { NSLog("[hold] тишина не вернулась: %@", "\(error)") }
            }
        }
    }

    /// Сам звук не выключаем: на нём уже может играть ролик.
    private func leave() {
        engine?.stop()
        engine = nil
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
    }
}
