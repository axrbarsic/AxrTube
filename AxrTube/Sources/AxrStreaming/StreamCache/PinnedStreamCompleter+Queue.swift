import Foundation

// MARK: - Очередь
//
// Лёгкий звук качается по несколько роликов сразу, полные ролики — по одному.
extension PinnedStreamCompleter {
    private enum Event: Sendable {
        case tick
        case finished(String, UUID, Outcome)
    }

    func run(pending: Pending, allowsMobileVideo: @escaping AllowsMobileVideo, report: @escaping GuardedReport) async {
        defer { loop = nil }
        await withTaskGroup(of: Event.self) { group in
            /// Что качается сейчас: ролик → лёгкий ли он.
            var running: [String: Bool] = [:], isTicking = false
            while !Task.isCancelled {
                let generation = wakeGeneration
                let ids = await pending()
                if ids.isEmpty, running.isEmpty {
                    if generation == wakeGeneration { break }
                    continue
                }
                retryAfter = retryAfter.filter { ids.contains($0.key) }
                failures = failures.filter { ids.contains($0.key) }
                let active = await proxy.activeVideoID
                if let active, ids.contains(active), await isLight(active) { await proxy.keepWholeTrack(active) }

                for (id, pin, light) in await next(ids, running: running, active: active) {
                    running[id] = light
                    group.addTask {
                        .finished(id, pin, await self.complete(id, pin: pin, allowsMobileVideo: allowsMobileVideo, report: report))
                    }
                }
                await tell(running: running.count)
                // Пока идут загрузки, могла появиться новая просьба: время от времени заглядываем в список.
                if !isTicking {
                    isTicking = true
                    let pause = running.isEmpty ? 3.0 : 1
                    group.addTask {
                        try? await Task.sleep(for: .seconds(pause))
                        return .tick
                    }
                }
                switch await group.next() {
                case .finished(let id, let pin, let outcome):
                    running[id] = nil
                    note(outcome, id: id, pin: pin)
                case .tick, nil: isTicking = false
                }
            }
            group.cancelAll()
        }
        await tell(running: 0)
    }

    public func setActivityHandler(_ handler: @escaping @Sendable (DownloadActivity.Now) async -> Void) { onActivity = handler }

    func count(_ data: Data) { received += data.count }

    /// Скорость меряется отрезками не короче секунды, иначе цифра прыгала бы.
    private func tell(running: Int) async {
        guard let onActivity else { return }
        let spent = Date().timeIntervalSince(measuredAt)
        if running == 0 { speed = 0 }
        if spent >= 0.9 {
            speed = running == 0 ? 0 : Double(received) / spent
            (received, measuredAt) = (0, Date())
        }
        var now = DownloadActivity.Now()
        (now.running, now.bytesPerSecond, now.pausedUntil) = (running, speed, pace.pausedUntil)
        now.missingSpace = await cache.missingSpace()
        now.failing = failures.values.count { $0 >= 3 }
        await onActivity(now)
    }

    private func next(_ ids: [String], running: [String: Bool], active: String?) async -> [(String, UUID, Bool)] {
        let isFree = hasFreeWiFi(), now = Date()
        guard network().available else { return [] }
        var chosen: [(String, UUID, Bool)] = [], hasHeavy = running.values.contains(false)
        for id in ids where id != active && running[id] == nil {
            let count = running.count + chosen.count
            guard count < pace.limit(isNews: false, isFree: isFree, now: now) else { break }
            guard let pin = await cache.pinGeneration(id) else { continue }
            if let retry = retryAfter[id], retry.generation == pin, retry.date > now { continue }
            let light = await isLight(id)
            if !light, hasHeavy { continue }
            if await isNews(id), count >= pace.limit(isNews: true, isFree: isFree, now: now) { break } // дальше в списке одни новинки
            if !light { hasHeavy = true }
            chosen.append((id, pin, light))
        }
        return chosen
    }

    private func note(_ outcome: Outcome, id: String, pin: UUID) {
        switch outcome {
        case .complete:
            (retryAfter[id], failures[id]) = (nil, nil)
            pace.succeeded()
        case .failed, .refused:
            failures[id, default: 0] += 1
            log.error("[pinned] \(id) не скачался, раз подряд: \(failures[id] ?? 1), отказ сервера: \(outcome == .refused)")
            retryAfter[id] = (pin, Date().addingTimeInterval(Self.pause(afterFailures: failures[id] ?? 1)))
            if outcome == .refused { pace.refused() } else { pace.failed() }
            if let until = pace.pausedUntil, until > Date() { log.notice("[pinned] YouTube отказывает, загрузки ждут до \(until)") }
        case .deferred:
            // Don't starve later audio saves when the first video is on hold.
            retryAfter[id] = (pin, Date().addingTimeInterval(2))
        }
    }

    func isNews(_ video: String) async -> Bool {
        await cache.named(video: video, name: PinnedStreamLibrary.freeNetworkMarker) == Data("1".utf8)
    }
}
