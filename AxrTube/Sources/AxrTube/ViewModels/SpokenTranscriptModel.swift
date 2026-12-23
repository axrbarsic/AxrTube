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
    /// Точное время звука. Часы экрана обновляются пять раз в секунду, для слов этого мало.
    var spokenTime: TimeInterval {
        if let target = pendingSeekTarget { return target }
        let exact = player.currentTime().seconds
        return isScrubbing || usesAirPlayRoute || !exact.isFinite ? currentTime : exact
    }

    /// Стенограмма для боевого режима: сначала с диска, иначе из сети, но только когда
    /// у звука уже есть запас. Первые секунды ролика текст у него сеть не отнимает.
    func loadSpokenTranscript() async {
        let video = currentVideo?.id
        for _ in 0..<60 {
            guard !Task.isCancelled, currentVideo?.id == video, let video else { return }
            if await CaptionShelf.shared.saved(video) != nil || currentVideo?.localFileURL != nil { break }
            let supply = CombatSupply(ranges: cachedTimeRanges, time: currentTime, duration: duration, isComplete: false)
            if isPlaying, supply.ahead >= 15 { break }
            try? await Task.sleep(for: .seconds(1))
        }
        await loadCombatTranscriptIfNeeded()
    }
}
