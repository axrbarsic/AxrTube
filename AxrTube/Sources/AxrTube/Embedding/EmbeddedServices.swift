#if os(iOS)
import QuartzCore
import AxrTubeCore

/// Живой звук для «Луча», который рисует сам Flutter: столбики громкости и вслед за ними форма волны.
@MainActor
public final class EmbeddedScope: NSObject {
    private let driver = WaveformFrameDriver()
    private let player: EmbeddedPlayer
    private let onHeard: ([Double]) -> Void
    private var link: CADisplayLink?

    public init(player: EmbeddedPlayer, onHeard: @escaping ([Double]) -> Void) {
        (self.player, self.onHeard) = (player, onHeard)
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = EffectClock.range
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Часы держат этот объект в памяти, поэтому их надо остановить.
    public func stop() {
        link?.invalidate()
        link = nil
        driver.stop()
    }

    @objc private func tick() {
        let isPlaying = player.player.timeControlStatus == .playing
        driver.synchronize(videoID: player.videoID ?? "", time: player.time, duration: player.duration, running: isPlaying, reduceMotion: false)
        guard isPlaying, !driver.displayedSamples.isEmpty, !driver.waveform.isEmpty else { return }
        onHeard((driver.displayedSamples + driver.waveform).map(Double.init))
    }
}

/// Голосовой поиск: слушает, пока экран подписан, и отдаёт текст по мере распознавания.
@MainActor
public final class EmbeddedVoice {
    private let capture = SystemVoiceSearchCapture()
    private let say: (_ text: String?, _ state: String?) -> Void
    private var isStopped = false

    public init(say: @escaping (_ text: String?, _ state: String?) -> Void) {
        self.say = say
        Task { await start() }
    }

    private func start() async {
        guard await capture.requestSpeechPermission(), await capture.requestMicrophonePermission() else { return tell(nil, "denied") }
        // Пока спрашивали, экран могли закрыть.
        guard !isStopped else { return }
        do {
            try capture.start { [weak self] news in
                self?.tell(news.text, news.end.map { $0 == .finished ? "finished" : "failed" })
            }
            tell(nil, "listening")
        } catch {
            tell(nil, "failed")
        }
    }

    private func tell(_ text: String?, _ state: String?) {
        if !isStopped { say(text, state) }
    }

    public func stop() {
        isStopped = true
        capture.stop()
    }
}

/// Замеры кадров всех эффектов: имя, вышло, даёт экран, чёткость.
@MainActor
public enum EmbeddedMeter {
    public static func listen(_ heard: @escaping (_ name: String, _ rate: Int, _ granted: Int, _ scale: Double) -> Void) {
        EffectSharpness.onMeasured = { heard($0, $1, $2, Double($3)) }
    }
}
#endif
