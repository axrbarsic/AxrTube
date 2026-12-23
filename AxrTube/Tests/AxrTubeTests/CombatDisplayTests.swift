import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Боевой режим: карточки и счётчик трафика")
struct CombatDisplayTests {
    private func item(_ shown: String, _ label: String? = nil) -> [String: Any] {
        var text: [String: Any] = ["simpleText": shown]
        if let label { text["accessibility"] = ["accessibilityData": ["label": label]] }
        return ["lineItemRenderer": ["text": text]]
    }

    private func metadata(_ lines: [[[String: Any]]]) -> [String: Any] {
        ["lines": lines.map { ["lineRenderer": ["items": $0]] }]
    }

    @Test("Просмотры и дата в первой строке, как сейчас отдаёт ТВ-лента канала")
    func singleLine() {
        let icon: [String: Any] = ["lineItemRenderer": ["icon": ["iconType": "PLAY_ARROW_OUTLINED"]]]
        let result = TileDetails(JSON(metadata([[
            icon, item("39K", "39 thousand views"), item("   "), item("5h ago", "5 hours ago"),
        ]])))
        #expect(result.views == 39_000 && result.published == "5 hours ago")
    }

    @Test("Название канала не принимается за дату и просмотры")
    func channelName() {
        let result = TileDetails(JSON(metadata([
            [item("10 Years Ago 24 views")], [item("1.2M views"), item("3 days ago")],
        ])))
        #expect(result.views == 1_200_000 && result.published == "3 days ago")
    }

    @Test("Полоска: позиция с телефона важнее процента YouTube")
    func watched() {
        var video = Video(id: "v", title: "t", channelTitle: "c", duration: 3_600)
        #expect(WatchedProgress(local: nil, video: video) == nil)
        video.watchProgress = 0.5
        #expect(WatchedProgress(local: nil, video: video)?.label == "Просмотрено 30 из 60 мин")
        #expect(WatchedProgress(local: nil, video: video)?.shortLabel == "30 из 60 мин")
        let local = VideoStateStore.State(position: 900, watchedFraction: 0.25, duration: 3_600)
        #expect(WatchedProgress(local: local, video: video)?.fraction == 0.25)
        let done = VideoStateStore.State(position: 3_600, watchedFraction: 1, duration: 3_600, isCompleted: true)
        #expect(WatchedProgress(local: done, video: video)?.label == "Просмотрено")
        #expect(WatchedProgress(local: done, video: video)?.isFinished == true)
        #expect(WatchedProgress(local: local, video: video)?.isFinished == false)
    }

    @Test("Нет даты в ответе — карточка молчит")
    func unknownDate() {
        let video = Video(id: "v", title: "t", channelTitle: "Канал")
        #expect(VideoPublicationFormatter.knownString(for: video) == nil)
        #expect(YouTubeMetaFormatter.metaLine(for: video, published: nil) == "Канал")
        #expect(YouTubeMetaFormatter.details(for: video, published: nil).isEmpty)
        #expect(YouTubeMetaFormatter.details(for: video, published: "2 дня назад") == "2 дня назад")
    }

    @Test("Счётчик раскладывает байты по времени и обнуляет ролик, но не запуск")
    func meter() {
        let meter = TrafficMeter()
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        meter.record(bytes: 4_000, from: start, to: start.addingTimeInterval(2))
        let value = meter.snapshot
        #expect(abs((value.parts[10_000] ?? 0) - 200) < 1)
        #expect(abs(value.speed(at: start.addingTimeInterval(1.95)) - 2_000) < 1)
        // Через полсекунды после конца скорость уже упала вдвое, через секунду её нет.
        #expect(abs(value.speed(at: start.addingTimeInterval(2.45)) - 1_000) < 1)
        #expect(value.speed(at: start.addingTimeInterval(3.05)) == 0)
        #expect(!value.isQuiet(at: start.addingTimeInterval(30)))
        #expect(value.isQuiet(at: start.addingTimeInterval(120)))
        meter.startVideo()
        #expect(meter.snapshot.video == 0)
        #expect(meter.snapshot.launch == 4_000)
    }

    @Test("Подписи и ступени шкалы")
    func labels() {
        #expect(TrafficFormatter.speed(48_200) == "48 КБ/с")
        #expect(TrafficFormatter.bytes(3_440_000) == "3,4 МБ")
        #expect(TrafficFormatter.bytes(999_600) == "1,0 МБ")
        #expect(TrafficFormatter.scaleTop(0) == 50_000)
        #expect(TrafficFormatter.scaleTop(120_000) == 200_000)
    }
}
