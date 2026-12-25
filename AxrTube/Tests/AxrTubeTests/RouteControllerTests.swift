import AVFoundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("RouteController", .serialized) @MainActor
struct RouteControllerTests {
    @Test func callPausesAndResumesOnce() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        let generation = f.route.generation
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        #expect(!f.vm.isPlaying && f.route.isInterrupted)
        #expect(f.route.generation == generation && f.route.interruption.wasPlaying)

        f.audio.send(.interruptionEnded(shouldResume: true))
        try await f.wait { f.vm.isPlaying }
        f.audio.send(.interruptionEnded(shouldResume: true))
        await f.settle()
        #expect(f.route.automaticResumeCount == 1)
        #expect(f.vm.player.currentItem === f.item)
        #expect(f.audio.backgroundTimes.isEmpty)
    }

    /// Голосовой ввод ChatGPT присылает «ended» без рекомендации продолжать.
    @Test func endWithoutRecommendationKeepsUserIntent() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.send(.interruptionEnded(shouldResume: false))
        try await f.wait { f.vm.isPlaying }
        #expect(f.route.automaticResumeCount == 1)
    }

    @Test func busySessionIsRetried() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        let before = f.audio.activations
        f.audio.allowsActivation = { $0 > before + 1 }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.send(.interruptionEnded(shouldResume: true))
        try await f.wait { f.vm.isPlaying }
        #expect(f.audio.activations == before + 2)
        #expect(f.route.automaticResumeCount == 1)
    }

    @Test func exhaustedRetriesStayPaused() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.allowsActivation = { _ in false }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.send(.interruptionEnded(shouldResume: true))
        await f.route.resumeTask?.value
        #expect(!f.vm.isPlaying && !f.route.interruption.pendingSystemResume)
        #expect(f.audio.backgroundTimes.isEmpty)
    }

    @Test func userPauseBeatsPendingRetry() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.route.retryDelays = [.milliseconds(50)]
        let before = f.audio.activations
        f.audio.allowsActivation = { $0 > before + 1 }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.send(.interruptionEnded(shouldResume: true))
        try await f.wait { f.audio.activations == before + 1 }
        f.route.userPause(reason: "test")
        await f.settle()
        #expect(f.audio.activations == before + 1)
        #expect(!f.vm.isPlaying && f.route.automaticResumeCount == 0)
    }

    /// Система приняла сессию, но пуск отклонён: право на возврат сохраняется.
    @Test func rejectedStartKeepsPermission() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        let before = f.audio.activations
        var pending: [Bool] = []
        f.audio.allowsActivation = { [route = f.route] attempt in
            pending.append(route.interruption.pendingSystemResume)
            if attempt == before + 1 { route.pauseClassification = (UUID(), Task {}) } else { route.cancelPauseClassification() }
            return true
        }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.send(.interruptionEnded(shouldResume: true))
        await f.route.resumeTask?.value
        #expect(pending == [true, true])
        #expect(f.route.automaticResumeCount == 1)
    }

    /// Щелчок после долгой паузы: iOS отобрала порт у сервера кэша, но звук продолжается с того же места.
    /// Порт достался прежний либо новый: во втором случае плеер обязан подключиться заново.
    @Test(arguments: [false, true]) func playAfterLostLocalServerContinues(portChanges: Bool) async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let sound = try Data(contentsOf: file)
        let server = LoopbackHTTPServer { _ in .init(status: 200, contentType: "audio/mp4", body: sound) }
        let port = try #require(await server.start())
        let old = try #require(URL(string: "http://127.0.0.1:\(port)/old.m4a"))
        f.route.userPause(reason: "test")
        let item = AVPlayerItem(url: old)
        f.vm.engine.install(item)
        try await f.wait { item.status == .readyToPlay }
        await item.seek(to: CMTime(seconds: 3, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)

        await server.loseListener()
        let spare = LoopbackHTTPServer { _ in .init(status: 200, contentType: "audio/mp4", body: sound) }
        f.route.revive = { current in
            // Как и прокси: о перезапуске сообщается один раз.
            guard current.lastPathComponent == "old.m4a",
                  let port = await (portChanges ? spare : server).ensureAlive() else { return nil }
            return URL(string: "http://127.0.0.1:\(port)/new.m4a")
        }
        f.route.userPlay(reason: "test")
        if portChanges {
            try await f.wait { (f.vm.player.currentItem?.asset as? AVURLAsset)?.url.lastPathComponent == "new.m4a" }
        }
        try await f.wait { f.vm.player.currentTime().seconds > 3.2 }
        #expect(f.route.allowsPlayback && f.vm.player.currentTime().seconds < 5)
        if !portChanges { #expect(server.starts == 2) }
    }

    /// На паузе и с живым сервером плеер не трогаем.
    @Test func liveServerKeepsPlayerItem() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.route.revive = { _ in nil }
        f.route.userPause(reason: "test")
        f.route.userPlay(reason: "test")
        await f.settle()
        #expect(f.vm.player.currentItem === f.item)
    }

    /// Нашёл хаос-тест: чужая просьба о тишине ждала своей секунды и глушила звук уже после нажатия «Пуск».
    @Test func userPlayBeatsPendingSilenceHint() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.route.userPause(reason: "test")
        f.audio.send(.silenceHintBegan)
        f.route.userPlay(reason: "test")
        await f.settle()
        #expect(f.vm.isPlaying && f.vm.player.rate > 0)
        f.audio.send(.silenceHintEnded)
        await f.settle()
        #expect(f.vm.isPlaying && f.route.automaticResumeCount == 0)
    }

    // MARK: - Диктовка и наушники

    @Test func microphonePauseIsNotUserPause() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.route.remotePause(reason: "microphone prelude")
        f.audio.moveRoute(to: nil, .deviceLost)
        f.audio.send(.interruptionBegan(routeDisconnected: true))
        await f.settle()
        #expect(!f.vm.isPlaying && f.route.isInterrupted)
        f.audio.moveRoute(to: nil, .deviceAdded)
        try await f.wait { f.vm.isPlaying }
        #expect(!f.route.isInterrupted && f.route.automaticResumeCount == 1)
    }

    @Test func remotePauseBecomesUserPause() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.route.remotePause(reason: "headphones")
        #expect(!f.vm.isPlaying && f.route.interruption.userWantsPlayback)
        try await f.wait { !f.route.interruption.userWantsPlayback }
        f.audio.moveRoute(to: nil, .deviceAdded)
        await f.settle()
        #expect(!f.vm.isPlaying)
    }

    @Test func pauseDuringInterruptionCancelsResume() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.send(.interruptionBegan(routeDisconnected: true))
        let activations = f.audio.activations
        f.route.remotePause(reason: "headphones")
        f.audio.moveRoute(to: nil, .deviceAdded)
        await f.settle()
        #expect(f.audio.activations == activations && !f.vm.isPlaying)
        #expect(!f.route.interruption.userWantsPlayback)
    }

    @Test func unpluggedHeadphonesDoNotPlayAloud() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.moveRoute(to: nil, .deviceLost)
        await f.settle()
        #expect(!f.vm.isPlaying && f.vm.player.rate == 0 && f.route.automaticResumeCount == 0)
        f.vm.togglePlayPause()
        #expect(f.vm.isPlaying)
    }

    // MARK: - Просьба о тишине

    @Test func shortSilenceHintIsIgnored() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.send(.silenceHintBegan)
        f.audio.send(.silenceHintEnded)
        await f.settle()
        #expect(f.vm.isPlaying && !f.route.isInterrupted)
        f.audio.send(.silenceHintBegan)
        try await f.wait { f.route.isInterrupted }
        f.audio.send(.silenceHintEnded)
        try await f.wait { f.vm.isPlaying }
    }

    @Test func missedHintEndIsNoticedOnForeground() async throws {
        let f = try await RouteFixture(receiver: "tv")
        defer { f.close() }
        f.audio.otherAudioWantsSilence = true
        f.audio.send(.silenceHintBegan)
        try await f.wait { f.route.isInterrupted }
        f.vm.handleForeground()
        #expect(f.route.isInterrupted)
        f.audio.otherAudioWantsSilence = false
        f.vm.handleForeground()
        try await f.wait { f.vm.isPlaying }
    }

    @Test func mixingPreferenceSkipsHintButNotCall() async throws {
        let f = try await RouteFixture(receiver: "tv")
        defer { f.close() }
        f.vm.settings.airPlayMixesWithOtherAudio = true
        f.route.refreshMixing()
        #expect(f.audio.isMixing)
        f.audio.send(.silenceHintBegan)
        await f.settle()
        #expect(f.vm.isPlaying)
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        #expect(!f.vm.isPlaying && f.route.isInterrupted)
    }

    // MARK: - Медиаслужбы и проверка звука

    @Test func mediaServicesResetWaitsForPlay() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.send(.mediaServicesLost)
        #expect(f.route.interruption.wasPlayingBeforeMediaServicesLoss && !f.vm.isPlaying)
        f.route.userPlay(reason: "too early")
        #expect(!f.vm.isPlaying)
        let configurations = f.audio.configurations
        f.audio.send(.mediaServicesReset)
        await f.settle()
        #expect(f.audio.configurations == configurations + 1)
        #expect(!f.vm.isPlaying && f.vm.player.currentItem !== f.item)
        f.route.userPlay(reason: "test")
        #expect(f.vm.isPlaying)
    }

    @Test func resetDuringCallDoesNotStealMicrophone() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.audio.send(.interruptionBegan(routeDisconnected: false))
        f.audio.send(.mediaServicesReset)
        await f.settle()
        #expect(f.route.isInterrupted && !f.vm.isPlaying && f.route.automaticResumeCount == 0)
    }

    @Test func slowReceiverKeepsItsItem() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.vm.player.pause()
        f.vm.engine.noteAdvancing()
        f.route.verifyResume(reason: "test", token: f.route.generation, item: f.item, wasExternal: true)
        #expect(f.vm.player.currentItem === f.item && f.route.repairedGeneration == nil && f.vm.isPlaying)
        // На самом телефоне вставший элемент пересобирается, но только один раз.
        f.vm.player.pause()
        f.route.verifyResume(reason: "test", token: f.route.generation, item: f.item, wasExternal: false)
        #expect(f.vm.player.currentItem !== f.item && f.route.repairedGeneration == f.route.generation)
    }

    @Test func stopReleasesSessionAndIgnoresPlay() async throws {
        let f = try await RouteFixture()
        defer { f.close() }
        f.vm.stop()
        #expect(f.audio.deactivations == 1)
        f.route.userPlay(reason: "Lock Screen Play")
        #expect(!f.vm.isPlaying)
    }
}
