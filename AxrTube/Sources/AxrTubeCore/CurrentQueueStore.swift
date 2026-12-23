import Foundation

/// Очередь: ролики, которые пользователь поставил играть друг за другом.
public actor CurrentQueueStore {
    public static let shared = CurrentQueueStore(defaults: .standard)
    /// Очередь притворяется плейлистом, чтобы плеер переключал ролики как обычно.
    public static let playlistID = "__current_queue__"
    private static let capacity = 500

    public private(set) var videos: [Video] { didSet { saved.save(videos) } }
    private let saved: SavedValue<[Video]>

    private init(defaults: UserDefaults) {
        saved = SavedValue("axr_queue", in: defaults)
        videos = saved.load() ?? []
    }

    /// Отдельное хранилище для тестов.
    init(suiteName: String) { self.init(defaults: UserDefaults(suiteName: suiteName) ?? .standard) }

    private func contains(_ video: Video) -> Bool { videos.contains { $0.id == video.id } }

    // MARK: Изменения

    public func append(_ video: Video) { ensureAppended(video) }

    /// `true`, если ролик теперь в очереди, даже когда он был там и раньше.
    @discardableResult
    public func ensureAppended(_ video: Video) -> Bool {
        if contains(video) { return true }
        if videos.count >= Self.capacity { return false }
        videos.append(video)
        return true
    }

    /// Ставит ролик сразу после указанного места; −1 означает начало.
    public func insertNext(_ video: Video, afterIndex: Int) {
        guard afterIndex >= -1, videos.count < Self.capacity, !contains(video) else { return }
        videos.insert(video, at: afterIndex < videos.count ? afterIndex + 1 : videos.count)
    }

    public func remove(at index: Int) {
        if videos.indices.contains(index) { videos.remove(at: index) }
    }

    /// Пока список был на экране, очередь могла смениться: чужие места не трогаем.
    public func move(from source: IndexSet, to destination: Int) {
        guard !source.isEmpty, source.allSatisfy(videos.indices.contains),
              destination >= 0, destination <= videos.count else { return }
        videos.move(fromOffsets: source, toOffset: destination)
    }

    public func clear() {
        videos = []
        saved.defaults.removeObject(forKey: saved.key)
    }

    /// Плейлист может содержать один ролик дважды, поэтому повторы сохраняются.
    public func replaceAll(with list: [Video]) { videos = Array(list.prefix(Self.capacity)) }

    /// Замена и выбор одним действием: между ними никто не вклинится.
    public func replaceAll(with list: [Video], selecting index: Int) -> Video? {
        replaceAll(with: list)
        return videoAt(index: index)
    }

    // MARK: Для плеера

    /// Ролик вместе с его местом в очереди.
    public func videoAt(index: Int) -> Video? {
        guard videos.indices.contains(index) else { return nil }
        var video = videos[index]
        (video.playlistId, video.playlistIndex) = (Self.playlistID, index)
        return video
    }

    public func remainingVideos(after index: Int) -> [Video] {
        index < -1 ? [] : videos.indices.filter { $0 > index }.compactMap(videoAt)
    }

    public var asPlaylistInfo: PlaylistInfo {
        PlaylistInfo(id: Self.playlistID, title: "Current Queue", videoCount: videos.count,
                     thumbnailURL: videos.first?.thumbnailURL)
    }
}
