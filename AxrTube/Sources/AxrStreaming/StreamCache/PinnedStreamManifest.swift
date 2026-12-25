import Foundation

/// A complete set of renditions derivable from the actual master, not whichever
/// child manifests happened to reach disk. Individual segments and init/key
/// files are checked separately, so a partial save cannot be marked playable.
package struct PinnedStreamManifest: Sendable {
    package struct Track: Sendable {
        let key: String
        let segments: [URL]
        let resources: [URL]
        let isAudio: Bool
    }

    package let source: StreamSource
    package let tracks: [Track]

    package static func read(_ video: String, cache: StreamSegmentCache) async -> Self? {
        if await string(cache, video, PinnedStreamLibrary.audioOnlyMarker) == PinnedStreamLibrary.lightMarkerValue {
            return await readLight(video, cache: cache)
        }
        guard let sourceData = await cache.named(video: video, name: StreamSource.fileName),
              let source = try? JSONDecoder().decode(StreamSource.self, from: sourceData),
              let master = await string(cache, video, "master"),
              let variant = await string(cache, video, "variant"),
              let selected = HLSPlaylistText.variants(in: master, base: source.master)
                .first(where: { HLSPlaylistText.renditionKey(for: $0.uri) == variant }) else { return nil }
        let audioOnly = await string(cache, video, PinnedStreamLibrary.audioOnlyMarker) == "1"
        let audio = HLSCachingProxy.audioRendition(in: master, base: source.master, group: selected.audioGroup)
        var urls = [(url: URL, isAudio: Bool)]()
        if !audioOnly || audio == nil { urls.append((selected.uri, false)) }
        if let audio { urls.append((audio, true)) }
        var tracks: [Track] = []
        let audioKeys = await cache.audioKeys(video: video, master: master, base: source.master)
        for (url, isAudio) in urls {
            let key = audioKeys[url] ?? HLSPlaylistText.renditionKey(for: url)
            guard let text = await string(cache, video, "pl-" + key),
                  let origin = await string(cache, video, "plurl-" + key).flatMap(URL.init(string:)) else { return nil }
            let info = HLSPlaylistText.mediaPlaylist(text, base: origin)
            guard info.isComplete else { return nil }
            tracks.append(Track(key: key, segments: info.segments, resources: info.resources, isAudio: isAudio))
        }
        guard Set(tracks.map(\.key)).count == tracks.count else { return nil }
        return Self(source: source, tracks: tracks)
    }

    /// Одна лёгкая дорожка без мастера: выбор сделан ещё при скачивании.
    private static func readLight(_ video: String, cache: StreamSegmentCache) async -> Self? {
        guard let data = await cache.named(video: video, name: CombatAudioTrack.pinnedFileName),
              let track = try? JSONDecoder().decode(CombatAudioTrack.self, from: data),
              let text = await string(cache, video, "pl-" + track.key) else { return nil }
        let info = HLSPlaylistText.mediaPlaylist(text, base: track.url)
        guard info.isComplete else { return nil }
        return Self(source: StreamSource(master: track.url, headers: ResolvedStream.webHeaders),
                    tracks: [Track(key: track.key, segments: info.segments, resources: info.resources, isAudio: true)])
    }

    package func state(_ video: String, cache: StreamSegmentCache) async -> (Double, Bool) {
        var done = 0, total = 0
        for track in tracks {
            let indices = await cache.cachedIndices(video: video, rendition: track.key)
            total += track.segments.count + track.resources.count
            done += track.segments.indices.filter { indices.contains($0) }.count
            for url in track.resources {
                if await cache.hasNamed(video: video, name: HLSPlaylistText.resourceName(url, rendition: track.key)) {
                    done += 1
                }
            }
        }
        return (total == 0 ? 0 : Double(done) / Double(total), total > 0 && done == total)
    }

    private static func string(_ cache: StreamSegmentCache, _ video: String, _ name: String) async -> String? {
        await cache.named(video: video, name: name).flatMap { String(data: $0, encoding: .utf8) }
    }
}
