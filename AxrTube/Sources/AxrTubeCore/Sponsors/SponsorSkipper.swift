import AVFoundation
import Observation

/// Что нужно от плеера, чтобы пропускать вставки.
@MainActor
public protocol SponsorSkipHost: AnyObject {
    var settings: AppSettings { get }
    var duration: Double { get }
    func seek(to seconds: Double)
    func handlePlaybackEnd()
    func showControls()
    /// Перемотка закончилась: ползунок сразу встаёт на место, не мигая старым временем.
    func snapCurrentTime(to seconds: Double)
}

/// Пропускает рекламные вставки внутри роликов или предлагает их пропустить.
@MainActor @Observable
public final class SponsorSkipper {
    public var segments: [SponsorSegment] = []
    /// Отрезок, для которого показана кнопка «Пропустить».
    public private(set) var offer: SponsorSegment?
    /// Перемотка идёт, время плеера пока старое.
    public private(set) var isJumping = false

    @ObservationIgnored public weak var host: (any SponsorSkipHost)?
    @ObservationIgnored public weak var player: AVPlayer?
    @ObservationIgnored private var jump = 0

    /// Вставка у самого конца: за ней уже нечего смотреть.
    private static let tail = 2.0

    public init() {}

    public func reset() {
        jump += 1
        (segments, isJumping) = ([], false)
        propose(nil)
    }

    public func check(at time: Double) {
        guard !isJumping else { return }
        guard let host, host.settings.sponsorBlockEnabled else { return propose(nil) }
        // Отрезки пересекаются: тот, что велено пропускать, важнее соседа с кнопкой.
        let current = segments.filter { $0.start <= time && time < $0.end }
        func first(_ action: AppSettings.SponsorBlockAction) -> SponsorSegment? {
            current.first { host.settings.sponsorAction(for: $0.category) == action }
        }
        guard let skipped = first(.skip) else { return propose(first(.showToast)) }
        propose(nil)
        if reachesEnd(skipped) { host.handlePlaybackEnd() } else { leap(to: skipped.end) }
    }

    /// Нажата кнопка «Пропустить».
    public func acceptOffer() {
        guard let offer else { return }
        propose(nil)
        if reachesEnd(offer) { host?.handlePlaybackEnd() } else {
            host?.seek(to: offer.end)
            host?.showControls()
        }
    }

    /// Проверка идёт несколько раз в секунду, экрану незачем перерисовываться зря.
    private func propose(_ segment: SponsorSegment?) {
        if offer != segment { offer = segment }
    }

    private func reachesEnd(_ segment: SponsorSegment) -> Bool {
        let measured = player?.currentItem?.duration.seconds ?? .nan
        let duration = measured.isFinite ? measured : host?.duration ?? 0
        return duration > 0 && segment.end >= duration - Self.tail
    }

    private func leap(to end: Double) {
        guard let player else { return }
        jump += 1
        isJumping = true
        let number = jump
        func point(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
        player.seek(to: point(end), toleranceBefore: .zero, toleranceAfter: point(0.5)) { [weak self] arrived in
            Task { @MainActor in
                guard let self, self.jump == number else { return }
                if arrived { self.host?.snapCurrentTime(to: end) }
                // Наблюдатель времени ещё мгновение присылает место до перемотки.
                try? await Task.sleep(for: .milliseconds(200))
                if self.jump == number { self.isJumping = false }
            }
        }
    }
}
