import Foundation
import Observation
import AxrTubeCore

/// Ведёт подсветку бегущей стенограммы. Своего таймера нет: просыпается к началу
/// следующего слова, а на паузе и за пределами экрана не работает вовсе.
@MainActor @Observable
final class SpokenTranscriptModel {
    private(set) var transcript = SpokenTranscript(cues: [])
    private(set) var line: Int?
    private(set) var word: Int?

    /// Чаще не нужно: столько занимает самое короткое слово.
    private static let shortestNap = 0.03
    /// Перемотку и паузу замечаем не позже этого срока.
    private static let longestNap = 0.25

    func show(_ cues: [CaptionCue]) {
        let new = SpokenTranscript(cues: cues)
        if new != transcript { transcript = new }
    }

    func move(to time: TimeInterval) {
        let line = transcript.line(at: time)
        let word = line.flatMap { transcript.lines[$0].word(at: time) }
        if self.line != line { self.line = line }
        if self.word != word { self.word = word }
    }

    func follow(_ vm: PlaybackViewModel) async {
        while !Task.isCancelled {
            let time = vm.spokenTime
            move(to: time)
            guard vm.isPlaying else { return }
            let rate = max(Double(vm.player.rate), 0.25)
            let wait = transcript.nextStart(after: time).map { ($0 - time) / rate } ?? Self.longestNap
            try? await Task.sleep(for: .seconds(min(max(wait, Self.shortestNap), Self.longestNap)))
        }
    }
}

extension PlaybackViewModel {
    private static let transcriptPatience = 12

    /// Точное время звука. Часы экрана обновляются пять раз в секунду, для слов этого мало.
    var spokenTime: TimeInterval {
        if let target = pendingSeekTarget { return target }
        let exact = player.currentTime().seconds
        return isScrubbing || usesAirPlayRoute || !exact.isFinite ? currentTime : exact
    }

    /// Сколько секунд доиграет без сети: на диске или уже в памяти плеера.
    var supplyAhead: Double {
        let buffered = (player.currentItem?.loadedTimeRanges ?? []).compactMap { value -> ClosedRange<Double>? in
            let start = value.timeRangeValue.start.seconds, end = value.timeRangeValue.end.seconds
            return start.isFinite && end.isFinite && end > start ? start...end : nil
        }
        return [cachedTimeRanges, buffered].map {
            CombatSupply(ranges: $0, time: shownTime, duration: duration, isComplete: false).ahead
        }.max() ?? 0
    }

    /// Стенограмма для боевого режима: сначала с диска, иначе из сети, но только когда
    /// у звука уже есть запас. Первые секунды ролика текст у него сеть не отнимает.
    /// Дольше `transcriptPatience` секунд не ждём: текст весит меньше одного куска звука.
    func loadSpokenTranscript() async {
        let video = currentVideo?.id
        for _ in 0..<Self.transcriptPatience {
            guard !Task.isCancelled, currentVideo?.id == video, let video else { return }
            if await CaptionShelf.shared.saved(video) != nil || currentVideo?.localFileURL != nil { break }
            if isPlaying, isFullyCached || supplyAhead >= 15 { break }
            try? await Task.sleep(for: .seconds(1))
        }
        await loadCombatTranscriptIfNeeded()
        // YouTube просил подождать: пробуем сами, когда срок выйдет, пока открыт этот же ролик.
        while captionsManager.transcriptState == .failed, let until = CaptionSource.shared.pausedUntil {
            try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow + .random(in: 1...5)))
            guard !Task.isCancelled, currentVideo?.id == video else { return }
            await loadCombatTranscriptIfNeeded()
        }
    }
}
