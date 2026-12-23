import Foundation

/// Плейлист эфира весит ~16 КБ и обычно запрашивается каждые 5 секунд
/// (~12 МБ/ч сверх звука). Здесь он берётся из сети раз в ~25 секунд, а новые
/// сегменты открываются плееру постепенно. Цена: ~30 секунд отставания от эфира.
struct LivePlaylistPacer: Sendable {
    static let holdBack = 6
    package private(set) var text = ""
    package private(set) var count = 0
    private(set) var firstSequence = 0
    package private(set) var target = 5.0
    package private(set) var fetchedAt = Date.distantPast
    package private(set) var ended = false
    private var shownEnd = 0

    package mutating func install(_ playlist: String, now: Date) {
        text = playlist
        fetchedAt = now
        ended = playlist.contains("#EXT-X-ENDLIST")
        count = 0
        for line in playlist.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                firstSequence = Int(line.dropFirst(22).trimmingCharacters(in: .whitespaces)) ?? 0
            } else if line.hasPrefix("#EXT-X-TARGETDURATION:") {
                target = max(1, Double(line.dropFirst(22)) ?? 5)
            } else if !line.hasPrefix("#") {
                count += 1
            }
        }
    }

    func needsFetch(now: Date) -> Bool {
        if text.isEmpty { return true }
        if ended { return false }
        return now.timeIntervalSince(fetchedAt) >= target * Double(Self.holdBack - 1)
    }

    /// Плейлист с открытой на данный момент частью. Конец никогда не откатывается.
    package mutating func visible(now: Date) -> String {
        guard !ended, count > Self.holdBack * 2 else { return text }
        let opened = Int(now.timeIntervalSince(fetchedAt) / target)
        let end = max(shownEnd, firstSequence + min(count, count - Self.holdBack + max(0, opened)))
        shownEnd = end
        let keep = min(count, max(1, end - firstSequence))
        guard keep < count else { return text }
        var out: [Substring] = [], seen = 0
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            out.append(line)
            if !line.hasPrefix("#") { seen += 1; if seen == keep { break } }
        }
        return out.joined(separator: "\n") + "\n"
    }
}

extension HLSCachingProxy {
    func livePlaylist(session id: String) async -> LoopbackHTTPServer.Response {
        guard let s = session, s.id == id, let track = s.direct else { return .init(status: 404) }
        if s.live.needsFetch(now: Date()), let (data, _) = try? await fetch(track.url, .streamAddress, headers: s.headers) {
            let text = String(decoding: data, as: UTF8.self)
            guard session?.id == id else { return .init(status: 404) }
            if text.hasPrefix("#EXTM3U") { session?.live.install(Self.absolute(text, base: track.url), now: Date()) }
        }
        guard session?.id == id, let text = session?.live.visible(now: Date()), !text.isEmpty else { return .init(status: 502) }
        return .init(status: 200, contentType: Self.playlistMime, body: Data(text.utf8))
    }

    /// Сегменты эфира плеер берёт прямо у YouTube, поэтому адреса нужны полные.
    private static func absolute(_ text: String, base: URL) -> String {
        text.components(separatedBy: "\n").map { line in
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("http") else { return line }
            return URL(string: line, relativeTo: base)?.absoluteString ?? line
        }.joined(separator: "\n")
    }
}
