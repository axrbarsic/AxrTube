import Foundation
import Testing
@testable import AxrModels
@testable import AxrTube

@Suite("Обещания и подробный журнал") struct PromiseTests {
    private let start = Date(timeIntervalSince1970: 0)

    @Test func brokenPromiseIsReportedOnceAndThenRestored() {
        var promise = Promise("звук", patience: 4)
        let answers = (0...8).map { promise.check(isKept: $0 == 8, at: start + Double($0)) }
        #expect(answers.firstIndex(of: .broken) == 4)
        #expect(answers.filter { $0 == .broken }.count == 1)
        #expect(answers.last == .restored(after: 8))
    }

    @Test func shortDelayAndResetAreNotBroken() {
        var promise = Promise("звук", patience: 4)
        #expect(promise.check(isKept: false, at: start) == nil)
        #expect(promise.check(isKept: true, at: start + 3) == nil)
        #expect(promise.check(isKept: false, at: start + 4) == nil)
        promise.reset()
        #expect(promise.check(isKept: false, at: start + 9) == nil)
    }

    @Test func settingsAreDescribedWithoutChannelNames() {
        var settings = AppSettings()
        #expect(SettingsJournal.summary(settings) == "всё по умолчанию")
        settings.combatMode.toggle()
        settings.blockedChannels = ["UC1": "Секретный канал"]
        let text = SettingsJournal.summary(settings)
        #expect(text.contains("combatMode: false → true") && text.contains("blockedChannels: 0 шт. → 1 шт."))
        #expect(!text.contains("Секретный") && !text.contains("UC1"))
    }

    /// В снимке есть всё нужное и нет адресов.
    @Test @MainActor func sceneIsCompleteAndPrivate() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        try await f.wait { f.vm.isPlaying && !f.vm.isLoading }
        let scene = PlaybackPromises.scene(f.vm)
        #expect(scene.contains("ролик route-fixture") && scene.contains("источник: файл, готов"))
        #expect(!scene.contains("file:") && !scene.contains("http"))
    }

    /// Приложение считает, что играет, а часы стоят: сторож замечает это, не зная причины. Пауза — не поломка.
    @Test @MainActor func stoppedClockIsNoticed() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        try await f.wait { f.vm.isPlaying && !f.vm.isLoading }
        let watch = PlaybackPromises()
        var broken: [String] = []
        watch.onBroken = { broken.append($0) }
        f.vm.player.replaceCurrentItem(with: nil)
        for second in 0...8 { watch.check(f.vm, at: start + Double(second)) }
        #expect(f.vm.isPlaying && broken == ["звук не идёт, хотя должен"])

        f.route.userPause(reason: "test")
        broken = []
        for second in 9...20 { watch.check(f.vm, at: start + Double(second)) }
        #expect(broken.isEmpty)
    }
}
