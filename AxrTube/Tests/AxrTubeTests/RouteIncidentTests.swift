import AVFoundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Два срыва AirPlay из журнала iPhone за 22 декабря 2026 (время UTC).
/// Оба раза систему прервало другое приложение, а «ended» не пришло.
@Suite("Срывы AirPlay 22 декабря", .serialized) @MainActor
struct RouteIncidentTests {
    private let tv = "fixture-tv"

    /// 18:01:38 — «began» приходит, пока приёмник ещё выбран, маршрут уходит следом.
    @Test func interruptionBeforeRouteLoss() async throws {
        let f = try await RouteFixture(receiver: tv)
        defer { f.close() }
        #expect(f.vm.isPlaying && f.vm.isAirPlaying)
        let place = f.vm.player.currentTime().seconds

        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.moveRoute(to: nil, .configuration)
        f.vm.reconcileAirPlayRoute()
        await expectSilentOnPhone(f, place: place)

        // 19:53 смена маршрута без причины; 20:09 подключились наушники.
        f.audio.moveRoute(to: nil, .other)
        f.audio.moveRoute(to: nil, .deviceAdded)
        await expectSilentOnPhone(f, place: place)
    }

    /// 21:50:29 — приложение в фоне, к моменту «began» система уже на динамике.
    @Test func routeLossBeforeInterruption() async throws {
        let f = try await RouteFixture(receiver: tv)
        defer { f.close() }
        f.vm.handleSceneInactive()
        f.vm.handleBackground()
        #expect(f.vm.isPlaying)
        let place = f.vm.player.currentTime().seconds

        f.audio.airPlayPort = nil
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.moveRoute(to: nil, .configuration)
        f.vm.reconcileAirPlayRoute()
        await expectSilentOnPhone(f, place: place)

        // 21:57:32 — вернулись в приложение: само ничего не запускается.
        f.audio.moveRoute(to: nil, .other)
        f.vm.handleForeground()
        await expectSilentOnPhone(f, place: place)

        // 21:57:42 — Play: звук с телефона, с того же места и с объяснением.
        f.vm.togglePlayPause()
        #expect(f.vm.isPlaying && f.vm.player.rate > 0)
        #expect(f.vm.player.currentItem === f.item)
        #expect(f.vm.player.currentTime().seconds >= place - 0.3)
        #expect(f.vm.toastMessage?.contains("AirPlay") == true)
    }

    /// Система всё же прислала «ended», но приёмника ещё нет: ждём именно его.
    @Test func lateEndWaitsForTheSameReceiver() async throws {
        let f = try await RouteFixture(receiver: tv)
        defer { f.close() }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.moveRoute(to: nil, .configuration)
        f.audio.send(.interruptionEnded(shouldResume: true))
        await f.settle()
        #expect(!f.vm.isPlaying && f.route.automaticResumeCount == 0)

        f.audio.moveRoute(to: "another-tv", .deviceAdded)
        await f.settle()
        #expect(!f.vm.isPlaying && f.route.automaticResumeCount == 0)

        f.audio.moveRoute(to: nil, .configuration)
        f.audio.moveRoute(to: tv, .deviceAdded)
        try await f.wait { f.route.automaticResumeCount == 1 }
        #expect(f.vm.isPlaying && f.vm.player.currentItem === f.item)
    }

    private func expectSilentOnPhone(_ f: RouteFixture, place: TimeInterval) async {
        await f.settle()
        #expect(!f.vm.isPlaying)
        #expect(f.vm.player.rate == 0)
        #expect(f.route.isInterrupted && !f.route.allowsPlayback)
        #expect(f.vm.player.currentItem === f.item)
        #expect(abs(f.vm.player.currentTime().seconds - place) < 0.5)
        #expect(!f.vm.requestPlaybackStart(reason: "late loader"))
        #expect(f.vm.error == nil && !f.vm.isLoading)
    }
}
