import Foundation
import Testing
@testable import AxrModels
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Новое в подписках") struct SubscriptionNewsTests {
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let news: SubscriptionNews

    init() { news = SubscriptionNews(defaults: defaults) }

    private func video(_ id: String, _ age: String?, channel: String = "Канал") -> Video {
        Video(id: id, title: id, channelTitle: channel, publishedTimeText: age, isShort: id.hasPrefix("s"))
    }

    private func later(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }

    private func meet() { news.receive([video("a", "2 часа назад"), video("b", "1 день назад")], isAccount: true, now: start) }

    @Test func firstMeetingHasNothingNew() {
        meet()
        #expect(news.items.isEmpty && !news.hasUnvisited)
    }

    @Test func onlyUnseenVideosAreNew() {
        meet()
        news.receive([video("n", "1 час назад"), video("a", "7 часов назад"), video("b", "1 день назад")], isAccount: true, now: later(5))
        #expect(news.items.map(\.id) == ["n"] && news.hasUnvisited && news.isNew("n") && !news.isNew("a"))
        news.receive([video("n", "1 час назад"), video("a", "7 часов назад")], isAccount: true, now: later(6))
        #expect(news.items.count == 1)
    }

    @Test func lateVideoInTheMiddleIsNewButOldPagesAreNot() {
        meet()
        news.receive([video("a", "7 часов назад"), video("late", "10 часов назад"), video("back", "3 месяца назад"), video("b", "1 день назад"),
                      video("old", "1 день назад"), video("s1", "1 час назад")], isAccount: true, now: later(5))
        #expect(news.items.map(\.id) == ["late"])
    }

    @Test func seenStaysUntilLeavingThenGoesAway() {
        meet()
        news.receive([video("n", "1 час назад"), video("m", "1 час назад"), video("a", nil)], isAccount: true, now: later(5))
        news.markShown("n")
        #expect(news.isNew("n"))
        // Приложение закрыли, не уходя с вкладки: увиденное не должно вернуться новым.
        #expect(SubscriptionNews(defaults: defaults).items.map(\.id) == ["m"])
        news.settle(now: later(6))
        #expect(news.items.map(\.id) == ["m"] && !news.hasUnvisited)
    }

    @Test func refreshAfterLongPauseStillFindsNew() {
        meet()
        news.receive([video("n", "1 час назад"), video("a", nil)], isAccount: true, now: later(5))
        news.markShown("n")
        news.dropShown()
        news.receive([video("m", "2 часа назад"), video("n", "3 часа назад")], isAccount: true, now: later(7))
        #expect(news.items.map(\.id) == ["m"])
    }

    @Test func openedLosesItsMarkButKeepsItsPlace() {
        meet()
        news.receive([video("n", "1 час назад")], isAccount: true, now: later(5))
        news.markOpened("n")
        #expect(!news.isNew("n") && news.items.count == 1 && !news.hasNews(channel: "", title: "Канал"))
    }

    @Test func otherAccountStartsOver() {
        meet()
        news.receive([video("g", "1 минуту назад")], isAccount: false, now: later(1))
        #expect(news.items.isEmpty)
        news.forget()
        #expect(SubscriptionNews(defaults: defaults).items.isEmpty)
    }

    @Test func summaryNamesChannels() {
        #expect(SubscriptionNews.summary([]) == "Нового нет")
        meet()
        news.receive([video("x", "1 час назад", channel: "Наки"), video("y", "1 час назад", channel: "Наки"),
                      video("z", "1 час назад", channel: "БЮРО")], isAccount: true, now: later(5))
        #expect(SubscriptionNews.summary(news.items) == "Появилось новых: 3\nНаки, БЮРО")
    }

    @Test func quietCheckAsksOnceInAWhile() async {
        let catalog = CatalogStub(), check = SubscriptionNewsCheck(news: news)
        catalog.pages["subscriptions"] = .of("a", "b")
        #expect(await check.run(catalog, as: .entered(1), now: start).count == 2)
        #expect(await check.run(catalog, as: .entered(1), now: later(0.1)).isEmpty)
        #expect(await check.run(catalog, as: .entered(1), now: later(1)).count == 2)
        #expect(catalog.asked.count == 2)
    }
}
