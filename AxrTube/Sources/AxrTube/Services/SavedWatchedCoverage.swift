import Foundation

/// Unique elapsed *media* intervals, not the furthest playhead or wall-clock
/// time. This evidence is scoped to a particular local copy of a video.
struct SavedWatchIntervals: Codable, Equatable {
    private(set) var ranges: [ClosedRange<Double>] = []

    private enum CodingKeys: String, CodingKey { case ranges }
    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try values.decode([ClosedRange<Double>].self, forKey: .ranges)
        guard decoded.count <= 512 else {
            throw DecodingError.dataCorruptedError(forKey: .ranges, in: values, debugDescription: "Too many watched intervals")
        }
        var previousEnd = -Double.infinity
        for interval in decoded {
            guard interval.lowerBound.isFinite, interval.upperBound.isFinite, interval.lowerBound >= 0,
                  interval.lowerBound > previousEnd, interval.upperBound > interval.lowerBound else {
                throw DecodingError.dataCorruptedError(forKey: .ranges, in: values, debugDescription: "Invalid watched intervals")
            }
            previousEnd = interval.upperBound
        }
        ranges = decoded
    }

    mutating func insert(_ range: ClosedRange<Double>) {
        guard range.lowerBound.isFinite, range.upperBound.isFinite,
              range.lowerBound >= 0, range.upperBound > range.lowerBound else { return }
        var lower = range.lowerBound, upper = range.upperBound
        let first = ranges.firstIndex { $0.upperBound >= lower } ?? ranges.endIndex
        var end = first
        while end < ranges.endIndex, ranges[end].lowerBound <= upper {
            lower = min(lower, ranges[end].lowerBound)
            upper = max(upper, ranges[end].upperBound)
            end += 1
        }
        // A heavily fragmented file is never promoted by rounding holes away.
        // At the cap, new disjoint intervals are simply not credited.
        guard first != end || ranges.count < 512 else { return }
        ranges.replaceSubrange(first..<end, with: [lower...upper])
    }

    func qualifies(duration: Double) -> Bool {
        guard duration.isFinite, duration > 30 else { return false }
        let seconds = ranges.reduce(0) { $0 + max(0, min(duration, $1.upperBound) - $1.lowerBound) }
        return seconds >= duration * 0.92
    }
}

/// Does not infer viewed time over process suspension, pause, seek or item swap.
/// Unknown progress must never turn into permission to delete.
@MainActor
final class SavedWatchedCoverage {
    private struct Record: Codable {
        let pin: Date
        var total: Double
        var intervals = SavedWatchIntervals()
    }
    private struct Sample {
        let time: Double, clock: Double, rate: Double
        let transport: UInt
    }
    private let defaults: UserDefaults
    private var activeID: String?
    private var record: Record?
    private var previous: Sample?
    private var dirty = false
    private var lastWrite: Double = 0
    init(defaults: UserDefaults) { self.defaults = defaults }

    private func key(_ id: String) -> String { "axr.savedStreams.played.v1." + id }

    func interrupt() { previous = nil; flush() }

    func leave() { interrupt(); activeID = nil; record = nil }

    func forget(_ id: String) {
        if activeID == id { dirty = false; previous = nil; activeID = nil; record = nil }
        defaults.removeObject(forKey: key(id))
    }

    private func flush() {
        guard dirty, let id = activeID, let record, let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: key(id))
        dirty = false
    }

    /// Returns true only when a new, confidently observed interval crosses
    /// the threshold. An old build's watchedAt is deliberately not evidence.
    func sample(id: String, pin: Date, time: Double, duration: Double, rate: Double,
                transport: UInt, playing: Bool, clock: Double) -> Bool {
        guard duration.isFinite, duration > 30, clock.isFinite,
              time.isFinite, time >= 0, time <= duration + 0.1 else { interrupt(); return false }
        if activeID != id || record?.pin != pin {
            leave()
            activeID = id
            record = defaults.data(forKey: key(id)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
            if record?.pin != pin { record = Record(pin: pin, total: duration) }
            lastWrite = clock
        }
        guard let total = record?.total else { return false }
        // A materially different item duration means ambiguous media identity.
        // Never apply coverage gathered for the longer/shorter timeline to it.
        if !total.isFinite || total <= 30 || abs(total - duration) > max(0.5, duration * 0.001) {
            previous = nil; record = Record(pin: pin, total: duration); dirty = true
            flush()
        }
        guard playing, rate.isFinite, rate > 0, rate <= 16 else { interrupt(); return false }
        let before = previous
        previous = Sample(time: min(time, duration), clock: clock, rate: rate, transport: transport)
        guard let before, before.transport == transport, before.rate == rate else { return false }
        let elapsed = clock - before.clock, distance = min(time, duration) - before.time
        guard elapsed > 0, elapsed <= 5, distance > 0,
              abs(distance - elapsed * rate) <= max(0.08, min(0.3, elapsed * rate * 0.15)) else { return false }

        let already = record?.intervals.qualifies(duration: duration) == true
        record?.intervals.insert(before.time...min(time, duration))
        let crossed = !already && record?.intervals.qualifies(duration: duration) == true
        dirty = true
        if crossed || clock - lastWrite >= 10 { flush(); lastWrite = clock }
        return crossed
    }
}
