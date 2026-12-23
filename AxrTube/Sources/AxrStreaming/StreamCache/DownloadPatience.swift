import Foundation

/// Когда закончить большую докачку: всё скачано или дальше дело не идёт и держать iPhone без сна незачем.
public struct DownloadPatience: Sendable {
    public enum Verdict: Equatable, Sendable { case going, finished, stuck }

    /// Короткий обрыв Wi-Fi или смена комнаты укладываются в это время.
    static let limit: TimeInterval = 90
    private var idleSince: Date?

    public init() {}

    public mutating func judge(_ overview: DownloadOverview?, now: Date = Date()) -> Verdict {
        guard let overview else { return .finished }
        guard !overview.isMoving else { idleSince = nil; return .going }
        let since = idleSince ?? now
        idleSince = since
        return now.timeIntervalSince(since) > Self.limit ? .stuck : .going
    }
}
