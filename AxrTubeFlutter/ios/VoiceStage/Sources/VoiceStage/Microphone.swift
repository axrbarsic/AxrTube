#if os(iOS)
@preconcurrency import AVFoundation
import VoiceInterpreter
import VoiceScript

/// Микрофон iPhone, 16 кГц. Пишет сам по себе: пока телефон думает над словами, следующие не теряются.
/// Слушает встроенным микрофоном, даже когда перевод звучит в наушниках: собеседник стоит рядом с телефоном, а не с ними.
final class Microphone: Mic, @unchecked Sendable {
    private struct Trouble: LocalizedError { let errorDescription: String? }

    private var engine = AVAudioEngine()
    private let lock = NSCondition()
    /// Включают и выключают запись разные потоки: по одному за раз.
    private let hand = NSLock()
    private let usual: SoundSetup
    private var gain: Gain
    private var waiting: [[Float]] = []
    private var isOn = true, isMuted = false, missed = 0
    private var watches: [any NSObjectProtocol] = []

    /// Запас примерно в тридцать секунд.
    private static let most = 300

    init(isQuiet: Bool, withoutNoise: Bool) throws {
        gain = Gain(isQuiet: isQuiet)
        usual = SoundSetup.now
        do {
            try SoundSetup.listen(withoutNoise: withoutNoise)
            try write()
        } catch {
            close()
            throw error
        }
        watch()
    }

    /// Каждый раз заново: прежний движок помнит прежний микрофон, и запись с другого его бы уронила.
    private func write() throws {
        engine = AVAudioEngine()
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let plain = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
              let goal = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: plain, to: goal) else { throw Trouble(errorDescription: "микрофон занят") }
        // Вызывается в потоке звука, поэтому с экраном никак не связан.
        let take: @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void = { [weak self] sound, _ in
            self?.take(Self.thin(sound, plain, goal, converter))
        }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format, block: take)
        engine.prepare()
        try engine.start()
    }

    /// Первый канал в 16 кГц.
    private static func thin(_ sound: AVAudioPCMBuffer, _ plain: AVAudioFormat, _ goal: AVAudioFormat, _ converter: AVAudioConverter) -> [Float] {
        guard let one = AVAudioPCMBuffer(pcmFormat: plain, frameCapacity: max(sound.frameLength, 1)), let from = sound.floatChannelData,
              let to = one.floatChannelData,
              let out = AVAudioPCMBuffer(pcmFormat: goal, frameCapacity: AVAudioFrameCount(Double(sound.frameLength) * 16_000 / plain.sampleRate) + 64)
        else { return [] }
        one.frameLength = sound.frameLength
        to[0].update(from: from[0], count: Int(sound.frameLength))
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = one
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            status.pointee = next == nil ? .noDataNow : .haveData
            defer { next = nil }
            return next
        }
        guard error == nil, let ready = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: ready[0], count: Int(out.frameLength)))
    }

    private func take(_ sound: [Float]) {
        lock.withLock {
            guard isOn, !isMuted, !sound.isEmpty else { return }
            waiting.append(gain.apply(sound))
            if waiting.count > Self.most {
                waiting.removeFirst()
                missed += 1
            }
            lock.signal()
        }
    }

    /// Звонок или другая программа забрали микрофон. Наушники надели или сняли — дорога звука новая, слушаем дальше.
    private func watch() {
        let center = NotificationCenter.default
        watches = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] news in
                if news.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.finish() }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in self?.renew() },
        ]
    }

    private func renew() {
        hand.withLock {
            guard lock.withLock({ isOn }), !engine.isRunning else { return }
            // Заиграл ролик: звук теперь его, а разговор окончен.
            if AVAudioSession.sharedInstance().category != .playAndRecord || (try? write()) == nil { finish() }
        }
    }

    func next() -> [Float]? {
        lock.withLock {
            if waiting.isEmpty, isOn { lock.wait(until: Date(timeIntervalSinceNow: 0.2)) }
            return waiting.isEmpty ? nil : waiting.removeFirst()
        }
    }

    var isAlive: Bool { lock.withLock { isOn || !waiting.isEmpty } }
    var level: Float { lock.withLock { isMuted ? 0 : gain.level } }
    var lost: Int { lock.withLock { missed } }

    func mute(_ isMuted: Bool) { lock.withLock { self.isMuted = isMuted } }

    func finish() {
        lock.withLock {
            isOn = false
            lock.broadcast()
        }
    }

    func close() {
        finish()
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        hand.withLock {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            usual.restore()
        }
    }
}
#endif
