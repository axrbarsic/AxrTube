import XCTest

/// Вкладки, поиск, настройки и ленты открываются и закрываются.
@MainActor
final class NavigationUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func expect(_ id: String, line: UInt = #line) {
        XCTAssertTrue(element(id).waitForExistence(timeout: 10), "Нет «\(id)»", line: line)
    }

    private func goBack() { app.navigationBars.buttons.firstMatch.tap() }

    func testTabsAndSettings() {
        expect("navigation.tabs")
        element("tab.subscriptions").tap()
        element("tab.you").tap()
        element("topbar.settings").tap()
        expect("settings.appearance")
        goBack()
        expect("navigation.tabs")
    }

    func testSearchReturnsToTheSameTab() {
        element("tab.you").tap()
        app.buttons["Поиск"].firstMatch.tap()
        expect("search.field")
        app.buttons["Назад"].firstMatch.tap()
        expect("topbar.settings")
    }

    func testRSSRejectsForeignLink() {
        element("tab.you").tap()
        let row = element("you.rssFeeds")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        expect("rss.view")
        app.buttons["Каналы"].firstMatch.tap()
        let field = app.textFields["Ссылка на канал"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("example.com/feed\n")
        let answer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Нужна ссылка'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
    }
}
