import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube

@Suite("Отметки просмотра") @MainActor struct WatchtimeTests {
    private let replay = YouTubeReplay { _ in .init(status: 204) }
    private var api: InnerTubeAPI { InnerTubeAPI(authToken: nil, session: replay.session) }

    /// Отметки в виде «ролик начало–конец»; начало просмотра — «ролик старт».
    private var reports: [String] {
        replay.requested.map { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "?" }
            guard url.lastPathComponent == "watchtime" else { return "\(value("docid")) старт" }
            return "\(value("docid")) \(Int(Double(value("st")) ?? -1))–\(Int(Double(value("et")) ?? -1))"
        }
    }

    private func tracker() -> WatchtimeTracker {
        WatchtimeTracker(api: api, states: VideoStateStore(suiteName: "watchtime-\(UUID().uuidString)"))
    }

    @Test func segmentsFollowEachOther() async {
        let tracker = tracker()
        await tracker.begin("a", session: "1")()
        await tracker.checkpoint(position: 30, duration: 100)
        await tracker.checkpoint(position: 50, duration: 100)
        // Перемотка назад: вывернутый отрезок не отправляем, следующий считаем с нового места.
        await tracker.checkpoint(position: 10, duration: 100)
        await tracker.checkpoint(position: 20, duration: 100)
        #expect(reports == ["a старт", "a 0–30", "a 30–50", "a 10–20"])
    }

    @Test func nextVideoReportsPrevious() async {
        let tracker = tracker()
        await tracker.begin("a", session: "1")()
        let finish = tracker.begin("b", session: "2", leavingAt: 40, of: 100)
        await finish()
        await tracker.checkpoint(position: 5, duration: 60)
        #expect(reports == ["a старт", "a 0–40", "b старт", "b 0–5"])
    }

    /// Пока отметка о прежнем ролике в пути, уже может идти следующий.
    @Test func lateReportDoesNotShiftNextVideo() async {
        let tracker = tracker()
        await tracker.begin("a", session: "1")()
        async let late: Void = tracker.checkpoint(position: 90, duration: 100)
        await Task.yield()
        _ = tracker.begin("b", session: "2")
        await late
        await tracker.checkpoint(position: 7, duration: 60)
        #expect(reports.last == "b 0–7")
    }

    /// Ролик открыли и закрыли раньше, чем пошёл звук: прежняя отметка цела.
    @Test func closingBeforeSoundKeepsTheMark() async {
        let states = VideoStateStore(suiteName: "watchtime-\(UUID().uuidString)")
        await states.save(videoId: "a", position: 100, duration: 100)
        let tracker = WatchtimeTracker(api: api, states: states)
        await tracker.begin("a", session: "1")()
        await tracker.checkpoint(position: 0, duration: 100)
        await tracker.begin("b", session: "2", leavingAt: 0, of: 100)()
        #expect(await states.state(for: "a")?.isCompleted == true)
    }

    @Test func nothingWithoutVideoOrLength() async {
        let tracker = tracker()
        await tracker.checkpoint(position: 5, duration: 10)
        await tracker.begin("a", session: "1")()
        await tracker.checkpoint(position: 5, duration: 0)
        #expect(reports.isEmpty)
    }
}
