import Foundation

/// Disk store for streamed HLS data, keyed by video, rendition and segment
/// index so a later session (with freshly signed URLs) reuses what earlier
/// sessions downloaded. Least-recently-played videos are evicted first.
public actor StreamSegmentCache {
    public static let shared = StreamSegmentCache(
        root: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AxrStreamCache", isDirectory: true),
        pinnedRoot: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AxrPinnedStreams", isDirectory: true),
        minimumFreeBytes: StreamCachePolicy.freeSpaceReserve
    )

    public let root: URL
    /// Videos the user saved ("Скачать"): outside Caches, never evicted.
    public let pinnedRoot: URL
    /// Upper bound for all cached streams.
    public var limitBytes: Int64
    private let fm = FileManager.default
    private var protectedVideo: String?
    private var pinGenerations: [String: UUID] = [:]
    private var transientBytes: Int64?
    private let minimumFreeBytes: Int64
    private let measureFree: (@Sendable (_ isAsked: Bool) -> Int64?)?
    /// Последняя запись, о которой просил пользователь, не поместилась.
    private var isShort = false

    /// Не хватило места для того, о чём попросили.
    public static let ranOutOfSpace = Notification.Name("axr.space.short")

    public init(root: URL, pinnedRoot: URL? = nil, limitBytes: Int64 = 2 * 1024 * 1024 * 1024,
                minimumFreeBytes: Int64 = 0, freeSpace: (@Sendable (_ isAsked: Bool) -> Int64?)? = nil) {
        measureFree = freeSpace
        self.root = root
        self.pinnedRoot = pinnedRoot ?? root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-pinned")
        self.limitBytes = max(0, limitBytes)
        self.minimumFreeBytes = max(0, minimumFreeBytes)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var pinned = self.pinnedRoot
        try? FileManager.default.createDirectory(at: pinned, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? pinned.setResourceValues(values)
    }

    public func setLimit(_ bytes: Int64) { limitBytes = max(0, bytes) }

    func applyCeiling(_ ceiling: Int64) {
        setLimit(StreamCachePolicy.limitBytes(availableCapacity: freeBytes(isAsked: false), reclaimable: freeBytes(isAsked: true), current: totalBytes(), ceiling: ceiling))
        evictIfNeeded()
    }

    // MARK: Paths

    package static func safe(_ component: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = String(component.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        return cleaned.isEmpty ? "_" : String(cleaned.prefix(64))
    }

    private func cacheDir(_ video: String) -> URL {
        root.appendingPathComponent(Self.safe(video), isDirectory: true)
    }

    private func pinnedDir(_ video: String) -> URL {
        pinnedRoot.appendingPathComponent(Self.safe(video), isDirectory: true)
    }

    /// Saved videos live in the pinned root; everything else in the cache.
    private func videoDir(_ video: String) -> URL {
        isPinned(video) ? pinnedDir(video) : cacheDir(video)
    }

    // MARK: Pinning

    public func isPinned(_ video: String) -> Bool {
        var isDirectory = ObjCBool(false)
        return fm.fileExists(atPath: pinnedDir(video).path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    func pinGeneration(_ video: String) -> UUID? {
        guard isPinned(video) else { return nil }
        if let generation = pinGenerations[video] { return generation }
        let generation = UUID()
        pinGenerations[video] = generation
        return generation
    }

    private func permits(_ expectedPin: UUID?, video: String) -> Bool {
        guard let expectedPin else { return !Task.isCancelled }
        return !Task.isCancelled && pinGeneration(video) == expectedPin
    }

    /// Moves what is already cached into permanent storage (no re-download);
    /// later segments of this video are written there too.
    @discardableResult
    public func pin(_ video: String) -> Bool {
        let target = pinnedDir(video)
        if isPinned(video) { return true }
        let source = cacheDir(video)
        if fm.fileExists(atPath: source.path), (try? fm.moveItem(at: source, to: target)) != nil {
            transientBytes = nil
            return true
        }
        return (try? fm.createDirectory(at: target, withIntermediateDirectories: true)) != nil
    }

    /// Deletes a saved video's data.
    public func unpin(_ video: String) {
        pinGenerations[video] = nil
        try? fm.removeItem(at: pinnedDir(video))
    }

    public func pinnedBytes(_ video: String) -> Int64 {
        Self.size(of: pinnedDir(video), fm: fm)
    }

    private func segmentURL(video: String, rendition: String, index: Int) -> URL {
        videoDir(video)
            .appendingPathComponent(Self.safe(rendition), isDirectory: true)
            .appendingPathComponent("\(index).seg")
    }

    private func namedURL(video: String, name: String) -> URL {
        videoDir(video).appendingPathComponent(Self.safe(name) + ".dat")
    }

    // MARK: Segments

    public func segment(video: String, rendition: String, index: Int) -> Data? {
        guard let data = try? Data(contentsOf: segmentURL(video: video, rendition: rendition, index: index)),
              !data.isEmpty else { return nil }
        return data
    }

    public func hasSegment(video: String, rendition: String, index: Int) -> Bool {
        fileSize(segmentURL(video: video, rendition: rendition, index: index)) > 0
    }

    public func cachedIndices(video: String, rendition: String) -> Set<Int> {
        let dir = videoDir(video).appendingPathComponent(Self.safe(rendition), isDirectory: true)
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return Set(files.compactMap { $0.pathExtension == "seg" && fileSize($0) > 0
            ? Int($0.deletingPathExtension().lastPathComponent) : nil })
    }

    /// False when the write failed (e.g. disk full): the segment is not cached.
    @discardableResult
    public func storeSegment(_ data: Data, video: String, rendition: String, index: Int,
                             expectedPin: UUID? = nil) -> Bool {
        guard index >= 0, permits(expectedPin, video: video) else { return false }
        return write(data, to: segmentURL(video: video, rendition: rendition, index: index),
                     protectFromEviction: video)
    }

    // MARK: Playlists and other small files

    public func named(video: String, name: String) -> Data? {
        try? Data(contentsOf: namedURL(video: video, name: name))
    }

    func hasNamed(video: String, name: String) -> Bool {
        fileSize(namedURL(video: video, name: name)) > 0
    }

    @discardableResult
    public func storeNamed(_ data: Data, video: String, name: String, expectedPin: UUID? = nil) -> Bool {
        guard permits(expectedPin, video: video) else { return false }
        return write(data, to: namedURL(video: video, name: name), protectFromEviction: video)
    }

    private func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private func write(_ data: Data, to url: URL, protectFromEviction video: String) -> Bool {
        guard !data.isEmpty else { return false }
        let cacheWrite = !isPinned(video)
        let delta = Int64(data.count) - fileSize(url)
        if cacheWrite {
            let target = max(0, limitBytes - max(delta, 0))
            evict(to: target, alsoProtect: video)
            guard totalBytes() + delta <= limitBytes else { return false }
        }
        // Большой остаток бережём от того, что приложение качает само. Просьбе пользователя он не помеха.
        let isAsked = video == protectedVideo || !cacheWrite && !isNews(video, writing: url)
        let reserve = isAsked ? min(minimumFreeBytes, StreamCachePolicy.playingReserve) : minimumFreeBytes
        if reserve > 0, let free = freeBytes(isAsked: isAsked), free < reserve + Int64(data.count) {
            if isAsked {
                isShort = true
                AppLog(category: "StreamCache").error("[space] не хватает места: свободно \(free >> 20) МБ, нужно \(reserve >> 20) МБ")
                NotificationCenter.default.post(name: Self.ranOutOfSpace, object: self)
            }
            return false
        }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Atomic: a half-written file must never be served as a segment.
        guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
        if isAsked { isShort = false }
        if cacheWrite, let transientBytes { self.transientBytes = max(0, transientBytes + delta) }
        return true
    }

    /// Сколько места нужно освободить, чтобы загрузки продолжились. `nil`, если места хватает.
    public func missingSpace() -> Int64? {
        guard isShort, let free = freeBytes(isAsked: true) else { return nil }
        let missing = min(minimumFreeBytes, StreamCachePolicy.playingReserve) + StreamCachePolicy.downloadRoom - free
        if missing <= 0 { isShort = false }
        return missing > 0 ? missing : nil
    }

    /// Новинка подписок, о которой не просили. Метку могут записывать прямо сейчас.
    private func isNews(_ video: String, writing url: URL) -> Bool {
        let marker = namedURL(video: video, name: PinnedStreamLibrary.freeNetworkMarker)
        return url == marker || (try? Data(contentsOf: marker)) == Data("1".utf8)
    }

    /// Для просьбы пользователя считается и то место, которое iOS освободит сама.
    private func freeBytes(isAsked: Bool) -> Int64? {
        if let measureFree { return measureFree(isAsked) }
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let plain = values?.volumeAvailableCapacity.map(Int64.init)
        guard isAsked, let reclaimable = values?.volumeAvailableCapacityForImportantUsage else { return plain }
        return max(plain ?? 0, reclaimable)
    }

    // MARK: Eviction

    /// Marks a video as playing: it is never evicted and becomes most recent.
    public func markPlaying(_ video: String) {
        protectedVideo = video
        let dir = videoDir(video)
        guard !isPinned(video) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: dir.path)
    }

    public func totalBytes() -> Int64 {
        if let transientBytes { return transientBytes }
        let bytes = directorySizes().reduce(0) { $0 + $1.bytes }
        transientBytes = bytes
        return bytes
    }

    /// Deletes least-recently-played videos until the cache fits the limit.
    public func evictIfNeeded() {
        evict(to: limitBytes)
    }

    private func evict(to limit: Int64, alsoProtect video: String? = nil) {
        guard totalBytes() > limit else { return }
        let protected = Set([protectedVideo, video].compactMap { $0 }.map(Self.safe))
        let entries = directorySizes().sorted { $0.date < $1.date }
        var total = entries.reduce(0) { $0 + $1.bytes }
        for entry in entries where total > limit {
            if protected.contains(entry.url.lastPathComponent) { continue }
            if (try? fm.removeItem(at: entry.url)) != nil { total -= entry.bytes }
        }
        transientBytes = total
    }

    public func removeAll() {
        try? fm.removeItem(at: root)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        transientBytes = nil
    }

    private func directorySizes() -> [(url: URL, date: Date, bytes: Int64)] {
        let videos = (try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]
        )) ?? []
        return videos.map { dir in
            let date = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return (dir, date, Self.size(of: dir, fm: fm))
        }
    }

    private static func size(of dir: URL, fm: FileManager) -> Int64 {
        var bytes: Int64 = 0
        if let walker = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let file as URL in walker {
                bytes += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
        }
        return bytes
    }
}
