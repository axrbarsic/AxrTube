import Foundation
#if os(macOS)
import VLCKit
#else
import MobileVLCKit
#endif

/// Плеер фильмов: любой файл с диска или торрент, который ещё качается.
/// О себе рассказывает теми же словами, что и плеер YouTube, поэтому экраны разницы не видят.
@MainActor
public final class FilmPlayer: NSObject {
    /// Так экраны просят показать именно этот плеер.
    public nonisolated static let texture = 2

    /// Движок раздачи знает точно, лежит ли на телефоне то, что просит плеер.
    public static var hasData: () -> Bool = { false }
    /// Дольше не верим и ему: значит, застрял сам плеер.
    private static let limit: TimeInterval = 15

    public var onReport: (([String: Any]) -> Void)?
    /// Идёт или остановился, перемотали: пора обновить «Пункт управления».
    public var onTurn: (() -> Void)?

    let screen = FilmScreen()
    var player: VLCMediaPlayer?
    private let keeper = FilmGuard()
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
    private var pace = FilmPace()
    /// Картинка, которую погасили за свёрнутым приложением.
    private var hidden: Int32?
    /// Сколько раз подряд поток обрывался, не дойдя до конца.
    private var breaks = 0
    private var isBroken = false

    public private(set) var id: String?
    public private(set) var title = ""
    public var time: TimeInterval { place }
    public var duration: TimeInterval { length }
    public var rate: Double { isMoving ? Double(speed) : 0 }

    private var isMoving: Bool {
        guard isWanted, !isEnded, problem == nil else { return false }
        // Начало и перемотка сюда не относятся: там место ещё не сдвинулось ни разу, и ждём по-настоящему.
        let still = Date().timeIntervalSince(movedAt)
        return still < pace.patience || still < Self.limit && (link?.isFileURL == true || Self.hasData())
    }

    override public init() {
        super.init()
        keeper.onWish = { [weak self] isPlaying in
            if let self, isWanted != isPlaying { setPlaying(isPlaying) }
        }
        keeper.onSight = { [weak self] in self?.see($0) }
    }

    // MARK: - Команды

    public func open(id: String, link: URL, title: String, start: TimeInterval, duration: TimeInterval) {
        shut()
        (self.id, self.link, self.title, length) = (id, link, title, duration)
        pace = FilmPace()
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
        (isWanted, isEnded, isBroken, problem, hidden) = (true, false, false, nil, nil)
        (place, movedAt) = (max(0, start), .distantPast)
        player.play()
        player.rate = speed
        keeper.hold(true)
        report()
    }

    public func toggle() { setPlaying(!isWanted || isEnded) }

    public func setPlaying(_ isOn: Bool) {
        guard id != nil else { return }
        if isOn, isEnded || isBroken || problem != nil { return restart(at: isEnded ? 0 : place) }
        // Пауза — не заминка: после неё шаг отсчитываем заново.
        if isOn, !isWanted, movedAt != .distantPast { movedAt = Date() }
        isWanted = isOn
        isOn ? player?.play() : player?.pause()
        keeper.hold(isOn)
        report()
        onTurn?()
    }

    public func seek(to wanted: TimeInterval) {
        guard id != nil else { return }
        let target = max(0, length > 0 ? min(wanted, length - 1) : wanted)
        if isEnded || isBroken || problem != nil { return restart(at: target) }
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
        keeper.hold(false)
        (id, link, title, length, place, isWanted, isEnded, problem) = (nil, nil, "", 0, 0, false, false, nil)
    }

    private func release() {
        guard let old = player else { return }
        player = nil
        FilmFarewell.bid(old)
    }

    /// За свёрнутым приложением идёт только звук: рисовать система там не даёт, а батарею это бережёт.
    private func see(_ isSeen: Bool) {
        guard let player else { return }
        if !isSeen, isWanted, !isEnded, hidden == nil, player.currentVideoTrackIndex >= 0 {
            hidden = player.currentVideoTrackIndex
            player.currentVideoTrackIndex = -1
        } else if isSeen, let track = hidden {
            hidden = nil
            player.currentVideoTrackIndex = track
        }
    }

    /// Поток кончился раньше фильма: движок торрентов перезапустился или сеть моргнула. Открываем с того же места.
    private func revive() {
        isBroken = true
        breaks += 1
        guard isWanted, breaks < 6 else {
            if isWanted { fail() }
            return
        }
        // Сам плеер просьбе не отдаём: удаляться в главном потоке ему нельзя.
        let broken = player.map(ObjectIdentifier.init)
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(breaks)) { [weak self] in
            guard let self, isBroken, isWanted, broken != nil, player.map(ObjectIdentifier.init) == broken else { return }
            restart(at: place)
        }
    }

    private func fail() {
        problem = link?.isFileURL == false ? "Раздача не отвечает. Попробуйте ещё раз" : "Этот файл не открылся"
        keeper.hold(false)
    }

    // MARK: - Сведения для экранов

    private func tick() {
        ScreenHold.renew()
        guard let player, !isEnded, !isBroken else { return }
        if let whole = player.media?.length.value?.doubleValue, whole > 0 { length = whole / 1000 }
        let now = (player.time.value?.doubleValue ?? 0) / 1000
        // Сразу после перемотки движок ещё называет прежнее место.
        if now > 0, abs(now - place) > 0.01, movedAt != .distantPast || abs(now - place) < 15 {
            let wasMoving = isMoving
            if movedAt != .distantPast { pace.note(Date().timeIntervalSince(movedAt)) }
            (place, movedAt, breaks) = (now, Date(), 0)
            if !wasMoving { onTurn?() }
        }
        // О конце движок говорит не всегда: стоит у самого конца и не собирается дальше — значит, досмотрели.
        let isAtEnd = length > 0 && place > length - 2 && movedAt != .distantPast
        if isAtEnd, isWanted, Date().timeIntervalSince(movedAt) > max(1.5, pace.patience) { return finish() }
        report()
    }

    private func finish() {
        guard !isEnded else { return }
        isEnded = true
        keeper.hold(false)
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
}

extension FilmPlayer: @preconcurrency VLCMediaPlayerDelegate {
    public func mediaPlayerStateChanged(_ news: Notification) {
        guard let sender = news.object as? VLCMediaPlayer, sender === player else { return }
        switch sender.state {
        case .ended:
            if link?.isFileURL != false || length > 0 && place > length - 15 { return finish() }
            revive()
        case .error:
            // Файл не открылся — такой файл. Торрент мог просто не успеть найти, у кого качать.
            if link?.isFileURL == false { revive() } else { fail() }
        default: break
        }
        report()
    }
}
