import Foundation
import Testing
@testable import AxrStreaming

@Suite("Ход загрузки") @MainActor struct DownloadActivityTests {
    private func entry(_ id: String, _ progress: Double, news: Bool = true) -> PinnedStream {
        PinnedStream(videoId: id, title: "T", channelTitle: "C", thumbnailURL: nil, duration: 60, pinnedAt: Date(),
                     progress: progress, isComplete: progress == 1, bytes: 0, fromNews: news ? true : nil)
    }

    private func now(_ running: Int, _ speed: Double = 0, paused: Date? = nil) -> DownloadActivity.Now {
        var now = DownloadActivity.Now()
        (now.running, now.bytesPerSecond, now.pausedUntil) = (running, speed, paused)
        return now
    }

    @Test func countsOnlyThisRun() throws {
        let activity = DownloadActivity()
        let old = entry("old", 1)
        activity.follow([old, entry("a", 0), entry("b", 0)])
        let half = [old, entry("a", 1), entry("b", 0.5)]
        activity.follow(half)
        activity.set(now(1, 3_000_000))
        let seen = try #require(activity.overview(half))
        #expect(seen.ready == 1 && seen.total == 2 && seen.waiting == 1 && seen.fraction == 0.75 && seen.isMoving)
        #expect(seen.status.hasPrefix("Качается: 1 · 3"))

        // Всё готово: показывать нечего, и следующий заход считается заново.
        let ready = [old, entry("a", 1), entry("b", 1)]
        activity.follow(ready)
        #expect(activity.overview(ready) == nil)
        activity.follow(ready + [entry("c", 0)])
        #expect(activity.overview(ready + [entry("c", 0)])?.total == 1)
    }

    @Test func removedVideosDoNotCount() {
        let activity = DownloadActivity()
        activity.follow([entry("a", 0), entry("b", 0)])
        #expect(activity.overview([entry("b", 0)])?.total == 1)
    }

    @Test func patienceEndsOnlyWhenDoneOrStuck() {
        let left = [entry("a", 0)], start = Date()
        func overview(_ running: Int) -> DownloadOverview? { DownloadOverview(left, now: now(running), isOnline: true, wifi: .free) }
        var patience = DownloadPatience()
        #expect(patience.judge(overview(3), now: start) == .going)
        #expect(patience.judge(overview(0), now: start.addingTimeInterval(1)) == .going)
        #expect(patience.judge(overview(0), now: start.addingTimeInterval(80)) == .going)
        // Загрузка ожила: отсчёт начинается заново.
        #expect(patience.judge(overview(1), now: start.addingTimeInterval(85)) == .going)
        #expect(patience.judge(overview(0), now: start.addingTimeInterval(100)) == .going)
        #expect(patience.judge(overview(0), now: start.addingTimeInterval(200)) == .stuck)
        #expect(patience.judge(nil, now: start) == .finished)
    }

    @Test func standstillIsExplained() {
        let news = [entry("a", 0)], date = Date()
        func status(_ now: DownloadActivity.Now, online: Bool = true, wifi: WiFiState = .free) -> String? {
            DownloadOverview(news, now: now, isOnline: online, wifi: wifi, date: date)?.status
        }
        #expect(status(now(1), online: false) == "Ждёт сеть")
        #expect(status(now(0), wifi: .saving)?.contains("экономия") == true && status(now(0), wifi: .none) == "Нет связи по Wi-Fi")
        #expect(status(now(0, paused: date.addingTimeInterval(600)))?.hasPrefix("Пауза до") == true)
        #expect(status(now(0, paused: date.addingTimeInterval(-1))) == "Ждёт очереди")
    }
}
