import XCTest

/// Настоящий ролик по ссылке: нужна сеть.
@MainActor
final class PlaybackUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
        app.open(URL(string: "axrtube://video/dQw4w9WgXcQ")!)
        XCTAssertTrue(element("watch.title").waitForExistence(timeout: 20), "Страница ролика не открылась")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Свернуть, развернуть и закрыть.
    func testMiniPlayer() {
        showControls()
        element("player.backButton").tap()
        XCTAssertTrue(element("miniPlayer").waitForExistence(timeout: 5))
        element("miniPlayer.open").tap()
        XCTAssertTrue(element("watch.title").waitForExistence(timeout: 5))
        showControls()
        element("player.backButton").tap()
        element("miniPlayer.close").tap()
        XCTAssertTrue(element("miniPlayer").waitForNonExistence(timeout: 5))
    }

    /// Время идёт, а на паузе стоит.
    func testPlaysAndPauses() {
        XCTAssertTrue(timeMoves(), "Ролик не играет")
        showControls()
        element("player.playPauseButton").tap()
        XCTAssertFalse(timeMoves(), "Пауза не остановила ролик")
    }

    private func showControls() {
        guard !element("player.backButton").waitForExistence(timeout: 1) else { return }
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)).tap()
        XCTAssertTrue(element("player.backButton").waitForExistence(timeout: 5))
    }

    private func timeMoves() -> Bool {
        showControls()
        let first = element("player.currentTimeLabel").label
        for _ in 0..<5 {
            Thread.sleep(forTimeInterval: 2)
            showControls()
            if element("player.currentTimeLabel").label != first { return true }
        }
        return false
    }
}
