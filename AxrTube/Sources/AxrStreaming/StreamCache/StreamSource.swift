import Foundation

/// Where a cached video's stream came from, saved so it can be replayed
/// offline and completed later.
public struct StreamSource: Codable, Sendable {
    public static let fileName = "source"
    public var master: URL
    public var headers: [String: String]

    /// Запасной мастер из прямых файлов. На диск не пишется: адреса живут часы.
    public var fileMaster: String?

    private enum CodingKeys: String, CodingKey { case master, headers }

    public init(master: URL, headers: [String: String], fileMaster: String? = nil) {
        self.master = master
        self.headers = headers
        self.fileMaster = fileMaster
    }
}

/// Segment timing of the rendition that carries the audio.
public struct StreamAudioTimeline: Sendable, Equatable {
    public var video: String
    public var rendition: String
    public var starts: [Double]
    public var durations: [Double]

    /// Segment containing time `t` (seconds).
    public func segment(at t: Double) -> Int? {
        guard !starts.isEmpty else { return nil }
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= t { low = mid } else { high = mid - 1 }
        }
        return low
    }
}
