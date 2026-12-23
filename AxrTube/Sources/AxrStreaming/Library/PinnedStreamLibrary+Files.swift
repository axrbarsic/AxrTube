import Foundation

/// Ролики, которые лежат в библиотеке готовым файлом.
extension PinnedStreamLibrary {
    public func fileURL(_ videoID: String) -> URL? {
        entry(videoID)?.file.flatMap(files.url)
    }

    /// Ролик для плеера: вместе с файлом, если он есть.
    public func playable(_ videoID: String) -> Video? {
        guard let entry = entry(videoID) else { return nil }
        var video = entry.video
        if let file = entry.file, let url = files.url(file) {
            video.localFileURL = url
            video.localMediaKind = file.kind
        }
        return video
    }

    /// Ставит готовый файл в запись о ролике, создавая её при необходимости.
    /// Бросает ошибку, если список не записался на диск: тогда прежний файл удалять нельзя.
    func attach(_ file: SavedFile, to video: Video, savedAt: Date) async throws {
        var updated = entries.filter { $0.videoId != video.id }
        let old = entry(video.id)
        updated.append(PinnedStream(
            videoId: video.id, title: old?.title ?? video.title, channelTitle: old?.channelTitle ?? video.channelTitle,
            thumbnailURL: old?.thumbnailURL ?? video.thumbnailURL, duration: old?.duration ?? video.duration ?? 0,
            pinnedAt: old?.pinnedAt ?? savedAt, progress: 1, isComplete: true, bytes: files.bytes(file),
            audioOnly: file.kind == .audio, watchedAt: old?.watchedAt, file: file
        ))
        updated.sort { $0.pinnedAt > $1.pinnedAt }
        try writeManifest(updated)
        entries = updated
        await cache.unpin(video.id) // сегменты той же записи больше не нужны
    }

    /// Ролики, у которых от прежней версии остался только файл.
    public var untitled: [String] { entries.filter { $0.title.isEmpty }.map(\.videoId) }

    public func describe(_ videoID: String, title: String, channelTitle: String) {
        guard !title.isEmpty, let index = entries.firstIndex(where: { $0.videoId == videoID }) else { return }
        entries[index].title = title
        entries[index].channelTitle = channelTitle
        try? writeManifest(entries)
    }
}
