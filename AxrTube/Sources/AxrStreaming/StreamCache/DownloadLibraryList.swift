import Foundation

/// One row of «Сохранённое».
public struct DownloadLibraryItem: Identifiable, Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case saved
        /// In YouTube «Смотреть позже», not on this phone yet.
        case watchLater
    }

    public enum State: Equatable, Sendable {
        case ready
        case pending(Double)
        case notDownloaded
    }

    public var id: String
    public var videoID: String
    public var title: String
    public var channelTitle: String
    public var thumbnailURL: URL?
    public var duration: Double
    public var source: Source
    public var state: State
    public var bytes: Int64
    public var date: Date?
    /// Only the audio track is on the phone.
    public var savedAudioOnly = false
    public var watched = false

    public var isAudio: Bool { savedAudioOnly }
    public var isInProgress: Bool {
        if case .pending = state { true } else { false }
    }
}

public enum DownloadLibraryList {
    /// Unified, newest first; unfinished downloads on top like YouTube.
    public static func items(saved: [PinnedStream], watchLater: [Video] = []) -> [DownloadLibraryItem] {
        var result = saved.map { s in
            DownloadLibraryItem(
                id: "saved::\(s.videoId)", videoID: s.videoId, title: s.title.isEmpty ? "Ролик без названия" : s.title, channelTitle: s.channelTitle,
                thumbnailURL: s.thumbnailURL, duration: s.duration, source: .saved,
                state: s.isComplete ? .ready : .pending(s.progress), bytes: s.bytes, date: s.pinnedAt,
                savedAudioOnly: s.isAudioOnly, watched: s.watchedAt != nil
            )
        }
        let known = Set(saved.map(\.videoId))
        for (rank, v) in watchLater.enumerated() where !known.contains(v.id) {
            result.append(DownloadLibraryItem(
                id: "wl::\(v.id)", videoID: v.id, title: v.title, channelTitle: v.channelTitle,
                thumbnailURL: v.thumbnailURL, duration: v.duration ?? 0, source: .watchLater,
                state: .notDownloaded, bytes: 0,
                // Keeps YouTube's order below everything on the phone.
                date: Date(timeIntervalSince1970: Double(-rank))
            ))
        }
        return result.sorted { a, b in
            let aActive = a.isInProgress, bActive = b.isInProgress
            if aActive != bActive { return aActive }
            return (a.date ?? .distantFuture) > (b.date ?? .distantFuture)
        }
    }

    /// Filter chips of «Сохранённое».
    public enum Filter: String, CaseIterable, Sendable {
        case all, unwatched, downloaded, audio

        public var title: String {
            switch self {
            case .all: "Все"
            case .unwatched: "Не просмотрено"
            case .downloaded: "Скачано"
            case .audio: "Только звук"
            }
        }

        public func includes(_ item: DownloadLibraryItem) -> Bool {
            switch self {
            case .all: true
            case .unwatched: !item.watched
            case .downloaded: item.state == .ready
            case .audio: item.isAudio
            }
        }
    }

    /// Status line under the title.
    public static func status(_ item: DownloadLibraryItem) -> String {
        let size = ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file)
        let kind = item.isAudio ? "Аудио" : "Видео"
        switch item.state {
        case .ready:
            let base = item.bytes > 0 ? "\(kind) · \(size)" : kind
            return item.watched ? base + " · просмотрено" : base
        case .pending(let progress):
            let amount = percent(progress)
            return amount > 0 ? "В очереди · сохранено \(amount)%" : "В очереди"
        case .notDownloaded: return "Смотреть позже · не скачано"
        }
    }

    /// Для узкого места на карточке: размер готового или процент скачанного.
    public static func shortStatus(_ entry: PinnedStream) -> String {
        if entry.isComplete { return ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file) }
        let amount = percent(entry.progress)
        return amount > 0 ? "\(amount)%" : "в очереди"
    }

    private static func percent(_ progress: Double) -> Int {
        progress.isFinite ? Int(min(max(progress, 0), 0.99) * 100) : 0
    }
}
