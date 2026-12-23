import Foundation
import os

extension HLSCachingProxy {
    package func fetch(_ url: URL, _ purpose: TrafficPurpose, headers: [String: String], allowsMobileNetwork: Bool = true) async throws -> (Data, String) {
        let request = Self.originRequest(url, headers: headers, allowsMobileNetwork: allowsMobileNetwork)
        let started = Date()
        let (data, response) = try await http.data(for: request, purpose)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 || status == 410 { throw URLError(.noPermissionsToReadFile) }
        guard !data.isEmpty, (200...299).contains(status) else {
            throw URLError(.badServerResponse)
        }
        record(bytes: data.count, seconds: Date().timeIntervalSince(started))
        return (data, response.mimeType ?? "application/octet-stream")
    }

    private func record(bytes: Int, seconds: TimeInterval) {
        estimate.record(bytes: bytes, seconds: seconds)
        if let data = try? JSONEncoder().encode(estimate) {
            UserDefaults.standard.set(data, forKey: estimateStorageKey)
        }
    }

    private func matchesSession(_ id: String) -> Bool { session?.id == id }

    /// Disk, then a running download, then a new download. Deduplicated.
    func loadSegment(session id: String, playlist pid: Int, index: Int) async -> (Data, String)? {
        guard let s = session, s.id == id, let pl = s.playlists[pid], pl.segments.indices.contains(index) else { return nil }
        let key = Self.key(pid, index)
        if let running = inFlight[key] { return await running.value?.payload }
        let url = pl.segments[index], headers = s.headers, video = s.video
        let rendition = pl.rendition, cachedMime = pl.mime
        let purpose: TrafficPurpose = s.audioOnly || pl.isAudio ? .audio : .video
        // Registered before any suspension so concurrent callers share it.
        let task = Task<SegmentResponse?, Never> { [weak self] in
            guard let self else { return nil }
            if pl.isFinite, let data = await self.cache.segment(video: video, rendition: rendition, index: index) {
                return SegmentResponse(data: data, mime: cachedMime, stored: true)
            }
            guard !s.cacheOnly, !Task.isCancelled, await self.matchesSession(id) else { return nil }
            let data: Data, mime: String
            do { (data, mime) = try await self.fetch(url, purpose, headers: headers) } catch {
                if (error as? URLError)?.code == .noPermissionsToReadFile {
                    await self.originRejected(session: id, playlist: pid)
                }
                return nil
            }
            guard !Task.isCancelled, await self.matchesSession(id) else { return nil }
            // A sliding manifest reuses indices for different data; never reuse
            // those bytes as though they were the first segment of a VOD.
            let stored = pl.isFinite
                ? await self.cache.storeSegment(data, video: video, rendition: rendition, index: index) : false
            return SegmentResponse(data: data, mime: mime, stored: stored)
        }
        inFlight[key] = task
        let result = await task.value
        guard session?.id == id else { return nil }
        inFlight[key] = nil
        if let result, result.stored {
            segmentStored(session: id, playlist: pid, index: index)
            session?.attempts[key] = nil
            session?.retryAt[key] = nil
        } else {
            let attempt = min((session?.attempts[key] ?? 0) + 1, 6)
            session?.attempts[key] = attempt
            session?.retryAt[key] = Date().addingTimeInterval(StreamCachePolicy.retryDelay(attempt: attempt))
        }
        if let result, session?.playlists[pid]?.mime != result.mime {
            session?.playlists[pid]?.mime = result.mime
            if result.stored { await cache.storeNamed(Data(result.mime.utf8), video: s.video, name: "mime-" + rendition) }
        }
        return session?.id == id ? result?.payload : nil
    }

    /// Next missing segment, preferring the rendition that is furthest
    /// behind in time so video and audio stay level.
    func claimJob(session id: String) -> (playlist: Int, index: Int)? {
        guard let s = session, s.id == id else { return nil }
        let now = Date()
        var best: (playlist: Int, index: Int, start: Double)?
        // Дорожка, с которой плеер уже ушёл, больше не качается.
        let currentAudio = s.playlists.filter(\.value.isAudio).max { $0.value.touched < $1.value.touched }?.key
        for (pid, pl) in s.playlists where pl.isFinite && (!pl.isAudio || pid == currentAudio) && now.timeIntervalSince(pl.touched) < 600 {
            let busy = Set(inFlight.keys.compactMap { k -> Int? in
                let parts = k.split(separator: ":")
                return parts.first == Substring(String(pid)) ? Int(parts[1]) : nil
            })
            let waiting = Set(s.retryAt.compactMap { k, at -> Int? in
                let parts = k.split(separator: ":")
                return at > now && parts.first == Substring(String(pid)) ? Int(parts[1]) : nil
            })
            if s.direct != nil {
                let skipped = skippedIndices(pl)
                let starts = skipped.isEmpty ? pl.starts : Self.heardStarts(durations: pl.durations, skipped: skipped)
                let index = session?.window.next(cursor: pl.cursor, starts: starts, done: pl.done.union(skipped),
                                                 unavailable: busy.union(waiting))
                return index.map { (pid, $0) }
            }
            guard let index = SegmentPrefetchPlanner.next(
                count: pl.segments.count, cursor: pl.cursor, done: pl.done,
                busy: busy.union(waiting), slots: 1
            ).first else { continue }
            let start = index < pl.starts.count ? pl.starts[index] : 0
            if best == nil || start < best!.start { best = (pid, index, start) }
        }
        return best.map { ($0.playlist, $0.index) }
    }

    func workLoop(session id: String) async {
        while !Task.isCancelled, session?.id == id {
            guard NetworkPathObserver.shared.isAvailable, let job = claimJob(session: id) else {
                try? await Task.sleep(for: .seconds(session?.direct != nil ? 3 : 1))
                continue
            }
            if await loadSegment(session: id, playlist: job.playlist, index: job.index) == nil {
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
