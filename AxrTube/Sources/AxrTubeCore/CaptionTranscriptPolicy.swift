import Foundation

public struct CaptionPlaybackIdentity: Equatable, Sendable {
    public let itemID: String
    public let generation: UInt64

    public init(itemID: String, generation: UInt64) {
        self.itemID = itemID
        self.generation = generation
    }
}

public enum CaptionTranscriptState: Equatable, Sendable {
    case loading
    case ready
    case translationPreparing
    case translationCurrentFragment
    case translationAhead
    case translationRemaining
    case translationRetryable
    case translationUnsupported
    case unavailable
    case failed
}

public enum CaptionTranscriptPolicy {
    /// Five updates per second keep active-cue highlighting responsive without
    /// polling or installing a second playback clock.
    public static let activeCueObserverInterval: TimeInterval = 0.2

    public static func normalizedCues(_ cues: [CaptionCue]) -> [CaptionCue] {
        let sorted = cues
            .filter { $0.startTime.isFinite && $0.endTime.isFinite && $0.endTime > $0.startTime }
            .map { cue in
                CaptionCue(
                    startTime: max(0, cue.startTime),
                    endTime: max(0, cue.endTime),
                    text: cue.text
                        .split(whereSeparator: { $0.isWhitespace })
                        .joined(separator: " "),
                    activationTime: cue.activationTime.map {
                        min(
                            max(0, cue.endTime),
                            max(max(0, cue.startTime), $0)
                        )
                    },
                    wordTimes: cue.wordTimes
                )
            }
            .filter { !$0.text.isEmpty }
            .sorted {
                if $0.startTime != $1.startTime { return $0.startTime < $1.startTime }
                if $0.endTime != $1.endTime { return $0.endTime < $1.endTime }
                return $0.text < $1.text
            }

        var seen = Set<CueKey>()
        return sorted.filter { cue in
            seen.insert(CueKey(cue)).inserted
        }
    }

    public static func activeCueIndex(in cues: [CaptionCue], at time: TimeInterval) -> Int? {
        guard time.isFinite else { return nil }
        return cues.lastIndex {
            $0.effectiveActivationTime <= time && $0.endTime > time
        }
    }

    public static func seekTarget(for cue: CaptionCue) -> TimeInterval {
        max(0, cue.startTime)
    }

    private struct CueKey: Hashable {
        let startMilliseconds: Int
        let endMilliseconds: Int
        let activationMilliseconds: Int?
        let text: String

        init(_ cue: CaptionCue) {
            startMilliseconds = Int((cue.startTime * 1_000).rounded())
            endMilliseconds = Int((cue.endTime * 1_000).rounded())
            activationMilliseconds = cue.activationTime.map {
                Int(($0 * 1_000).rounded())
            }
            text = cue.text
        }
    }
}
