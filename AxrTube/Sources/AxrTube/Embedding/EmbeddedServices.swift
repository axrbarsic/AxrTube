#if os(iOS)
import QuartzCore
import AxrTubeCore

/// Кэш просмотра для экранов Flutter: сколько занято, предел, очистка и следующий ролик заранее.
public enum EmbeddedStreams {
    public static func size() async -> Int { Int(await StreamSegmentCache.shared.totalBytes()) }

    /// Скачано ли от ролика хоть что-нибудь.
    public static func has(_ video: String) async -> Bool {
        for name in [CombatAudioTrack.fileName, StreamSource.fileName] {
            if await StreamSegmentCache.shared.named(video: video, name: name) != nil { return true }
        }
        return false
    }

    /// Лежит ли на телефоне весь ролик: одна лёгкая дорожка или видео со звуком.
    public static func isWhole(_ video: String, sound: Bool) async -> Bool {
        let cache = StreamSegmentCache.shared
        if sound, let data = await cache.named(video: video, name: CombatAudioTrack.fileName),
           let track = try? JSONDecoder().decode(CombatAudioTrack.self, from: data),
           await HLSCachingProxy.shared.hasWholeRendition(track.key, video: video) { return true }
        guard let manifest = await PinnedStreamManifest.read(video, cache: cache) else { return false }
        return await manifest.state(video, cache: cache).1
    }

    public static func setLimit(megabytes: Int) async { await HLSCachingProxy.shared.setCacheCeiling(megabytes: megabytes) }
    public static func clear() async { await HLSCachingProxy.shared.clearCache() }

    /// Первая минута ролика. Отдельный файл со звуком и так открывается сразу.
    public static func prepare(_ source: EmbeddedSource, maxHeight: Int?) async {
        guard source.keeps, source.isHLS else { return }
        await HLSCachingProxy.shared.prefetchHead(videoID: source.id, masterURL: source.url, headers: source.headers, preferredMaxHeight: maxHeight)
    }
}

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
