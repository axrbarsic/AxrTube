import AppKit
import VLCKit

/// Плеер фильмов: любой файл с диска или торрент, который ещё качается.
/// О себе рассказывает теми же словами, что и плеер YouTube, поэтому экраны разницы не видят.
@MainActor
public final class FilmPlayer: NSObject {
    /// Так экраны просят показать именно этот плеер.
    public nonisolated static let texture = 2
    /// Дольше стоять на месте — значит, ждать данных.
    private static let patience: TimeInterval = 0.8

    public var onReport: (([String: Any]) -> Void)?
    /// Идёт или остановился, перемотали: пора обновить «Пункт управления».
    public var onTurn: (() -> Void)?

    let screen = FilmScreen()
    private var player: VLCMediaPlayer?
    private var link: URL?
    private var clock: Timer?
    private var last: NSDictionary?
    private var isWanted = false, isEnded = false
    private var problem: String?
    private var speed: Float = 1
    private var length: TimeInterval = 0
    /// Последнее место и когда оно сменилось.
    private var place: TimeInterval = 0
    private var movedAt = Date()
    private var activity: (any NSObjectProtocol)?

    public private(set) var id: String?
    public private(set) var title = ""
    public var time: TimeInterval { place }
    public var duration: TimeInterval { length }
    public var rate: Double { isMoving ? Double(speed) : 0 }

    private var isMoving: Bool { isWanted && !isEnded && problem == nil && Date().timeIntervalSince(movedAt) < Self.patience }

    // MARK: - Команды

    public func open(id: String, link: URL, title: String, start: TimeInterval, duration: TimeInterval) {
        shut()
        (self.id, self.link, self.title, length) = (id, link, title, duration)
        begin(at: start)
        let clock = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    private func begin(at start: TimeInterval) {
        guard let link else { return }
        let media = VLCMedia(url: link)
        media.addOptions([
            "start-time": String(format: "%.1f", max(0, start)),
            // Русская дорожка, если она есть; надписи включают сами.
            "audio-language": "rus,ru",
            "network-caching": 1500,
            "no-video-title-show": NSNull(),
        ])
        let player = VLCMediaPlayer()
        player.drawable = screen.canvas
        player.delegate = self
        player.media = media
        self.player = player
        (isWanted, isEnded, problem, place, movedAt) = (true, false, nil, max(0, start), .distantPast)
        player.play()
        player.rate = speed
        keepAwake(true)
        report()
    }

    public func toggle() { setPlaying(!isWanted || isEnded) }

    public func setPlaying(_ isOn: Bool) {
        guard id != nil else { return }
        if isOn, isEnded || problem != nil { return restart(at: isEnded ? 0 : place) }
        isWanted = isOn
        isOn ? player?.play() : player?.pause()
        keepAwake(isOn)
        report()
        onTurn?()
    }

    public func seek(to wanted: TimeInterval) {
        guard id != nil else { return }
        let target = max(0, length > 0 ? min(wanted, length - 1) : wanted)
        if isEnded || problem != nil { return restart(at: target) }
        (place, movedAt) = (target, .distantPast)
        player?.time = VLCTime(int: Int32(clamping: Int(target * 1000)))
        report()
        onTurn?()
    }

    public func setSpeed(_ speed: Double) {
        self.speed = Float(speed)
        player?.rate = self.speed
    }

    /// Дорожка файла, `#номер`. Язык словом сюда не относится: его выбрали при открытии.
    public func setSound(_ name: String?) {
        guard let name, name.hasPrefix("#"), let index = Int32(name.dropFirst()) else { return }
        player?.currentAudioTrackIndex = index
        report()
    }

    /// Надписи внутри файла; −1 — без них.
    public func setWords(_ index: Int) {
        player?.currentVideoSubTitleIndex = Int32(index)
        report()
    }

    public func stop() {
        shut()
        report()
    }

    private func restart(at place: TimeInterval) {
        release()
        begin(at: place)
        onTurn?()
    }

    private func shut() {
        clock?.invalidate()
        clock = nil
        release()
        keepAwake(false)
        (id, link, title, length, place, isWanted, isEnded, problem) = (nil, nil, "", 0, 0, false, false, nil)
    }

    private func release() {
        guard let old = player else { return }
        player = nil
        old.delegate = nil
        // Остановка ждёт сеть, а торрент может молчать: экран при этом замирать не должен.
        old.drawable = nil
        let held = Held(old)
        DispatchQueue.global(qos: .utility).async { held.player.stop() }
    }

    private struct Held: @unchecked Sendable {
        let player: VLCMediaPlayer
        init(_ player: VLCMediaPlayer) { self.player = player }
    }

    private func keepAwake(_ isNeeded: Bool) {
        if isNeeded, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Идёт фильм")
        } else if !isNeeded, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    // MARK: - Сведения для экранов

    private func tick() {
        guard let player, !isEnded else { return }
        if let whole = player.media?.length.value?.doubleValue, whole > 0 { length = whole / 1000 }
        let now = (player.time.value?.doubleValue ?? 0) / 1000
        // Сразу после перемотки движок ещё называет прежнее место.
        if now > 0, abs(now - place) > 0.01, movedAt != .distantPast || abs(now - place) < 15 {
            let wasMoving = isMoving
            (place, movedAt) = (now, Date())
            if !wasMoving { onTurn?() }
        }
        // О конце движок говорит не всегда: стоит у самого конца и не собирается дальше — значит, досмотрели.
        let isAtEnd = length > 0 && place > length - 2 && movedAt != .distantPast
        if isAtEnd, isWanted, Date().timeIntervalSince(movedAt) > 1.5 { return finish() }
        report()
    }

    private func finish() {
        guard !isEnded else { return }
        isEnded = true
        keepAwake(false)
        report()
        onTurn?()
    }

    public func repeatReport() {
        last = nil
        report()
    }

    private func report() {
        let size = player?.videoSize ?? .zero
        var news: [String: Any] = [
            "playing": isMoving, "loading": isWanted && !isMoving && !isEnded && problem == nil, "ended": isEnded,
            "texture": Self.texture, "width": Int(size.width), "height": Int(size.height),
            "position": Int(place * 1000), "buffered": Int(place * 1000), "sounds": sounds, "words": words,
        ]
        news["video"] = id
        news["error"] = problem
        if size.width > 0 { news["shown"] = screen.isShown }
        if length > 0 { news["duration"] = Int(length * 1000) }
        guard last?.isEqual(to: news) != true else { return }
        last = news as NSDictionary
        onReport?(news)
    }

    private var sounds: [[String: Any]] {
        guard let player else { return [] }
        return tracks(player.audioTrackNames, player.audioTrackIndexes).map {
            ["language": "#\($0.0)", "name": $0.1, "original": false, "selected": $0.0 == Int(player.currentAudioTrackIndex)]
        }
    }

    private var words: [[String: Any]] {
        guard let player else { return [] }
        return tracks(player.videoSubTitlesNames, player.videoSubTitlesIndexes).map {
            ["language": "#\($0.0)", "name": $0.1, "original": false, "selected": $0.0 == Int(player.currentVideoSubTitleIndex)]
        }
    }

    /// Строку «выключить» движок ставит в начало с номером −1.
    private func tracks(_ names: [Any], _ numbers: [Any]) -> [(Int, String)] {
        zip(numbers, names).compactMap { number, name in
            guard let index = (number as? NSNumber)?.intValue, index >= 0 else { return nil }
            return (index, name as? String ?? "Дорожка \(index)")
        }
    }
}

extension FilmPlayer: @preconcurrency VLCMediaPlayerDelegate {
    public func mediaPlayerStateChanged(_ news: Notification) {
        guard let sender = news.object as? VLCMediaPlayer, sender === player else { return }
        switch sender.state {
        case .ended: return finish()
        case .error:
            problem = "Этот файл не открылся"
            keepAwake(false)
        default: break
        }
        report()
    }
}
