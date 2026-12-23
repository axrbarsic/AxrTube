import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrTube
@testable import AxrTubeCore

@Suite("Поведение плеера") @MainActor
struct PlayerBehaviourTests {
    private func player(queue: [String] = []) async -> PlaybackViewModel {
        let store = CurrentQueueStore(suiteName: "player-\(UUID().uuidString)")
        await store.replaceAll(with: queue.map(video))
        let vm = PlaybackViewModel(currentQueue: store)
        vm.settings.historyState = .disabled
        vm.settings.queueShuffleEnabled = false
        vm.settings.shuffleEnabled = false
        vm.settings.loopEnabled = false
        return vm
    }

    private func video(_ id: String) -> Video { Video(id: id, title: id, channelTitle: "Канал") }

    // MARK: Конец ролика

    @Test func queueGoesOnAndThenRecommendationsPlay() async throws {
        let vm = await player(queue: ["q1", "q2"])
        defer { vm.stop(discardItem: true) }
        vm.settings.autoplayEnabled = true
        vm.currentVideo = await vm.currentQueue.videoAt(index: 0)
        vm.handlePlaybackEnd()
        await eventually { vm.currentVideo?.id == "q2" }
        #expect(!vm.videoEnded)

        vm.relatedVideos = [video("r1")]
        vm.handlePlaybackEnd()
        await eventually { vm.currentVideo?.id == "r1" }
        #expect(await vm.currentQueue.videos.isEmpty)
    }

    @Test func nothingStartsWhenAutoplayIsOff() async throws {
        let vm = await player()
        vm.settings.autoplayEnabled = false
        vm.currentVideo = video("a")
        vm.relatedVideos = [video("b")]
        vm.handlePlaybackEnd()
        #expect(vm.videoEnded && vm.currentVideo?.id == "a")
    }

    @Test func pausePressedDuringTheSearchWins() async throws {
        let vm = await player(queue: ["q1", "q2"])
        vm.settings.autoplayEnabled = true
        vm.currentVideo = await vm.currentQueue.videoAt(index: 0)
        vm.handlePlaybackEnd()
        vm.route.userPause(reason: "test")
        await vm.navigationTask?.value
        #expect(vm.currentVideo?.id == "q1")
    }

    @Test func recommendationsSkipWhatWasJustWatched() async {
        let vm = await player()
        defer { vm.stop(discardItem: true) }
        vm.currentVideo = video("b")
        vm.history = [video("a")]
        vm.relatedVideos = [video("a"), video("c")]
        vm.playNext()
        #expect(vm.currentVideo?.id == "c")
    }

    // MARK: Выбор запоминается

    @Test func choicesAreSaved() async {
        let vm = await player()
        var saved = AppSettings()
        vm.saveSettings = { $0(&saved) }
        vm.selectAudioTrack(AudioTrack(id: "de", name: "Deutsch", languageCode: "de", isOriginal: false))
        #expect(saved.preferredAudioLanguage == "de" && vm.settings.preferredAudioLanguage == "de")
        vm.selectAudioTrack(nil)
        #expect(saved.preferredAudioLanguage == nil)
    }

    @Test func fullScreenKeepsButtonsLonger() async {
        let vm = await player()
        vm.settings.controlsHideTimeout = 4
        #expect(vm.controlsTimeout == .seconds(4))
        vm.isLandscape = true
        #expect(vm.controlsTimeout == .seconds(6))
    }

    // MARK: Оценка

    private struct Refused: Error {}

    @Test func ratingDoesNotMoveToAnotherVideo() async throws {
        let (answer, release) = AsyncStream<Void>.makeStream()
        var failures = 0
        let rating = VideoRating { _, _ in
            for await _ in answer {}
            throw Refused()
        }
        rating.reset(for: "a")
        rating.toggle(.like) { failures += 1 }
        #expect(rating.status == .like)
        rating.reset(for: "b")
        #expect(rating.status == .none)
        rating.show(.dislike, for: "b")
        rating.show(.like, for: "a")
        release.finish()
        try await Task.sleep(for: .milliseconds(50))
        #expect(rating.status == .dislike && failures == 0)
    }

    @Test func refusedRatingReturns() async throws {
        var failures = 0
        let rating = VideoRating { _, _ in throw Refused() }
        rating.reset(for: "a")
        rating.show(.dislike, for: "a")
        rating.toggle(.like) { failures += 1 }
        rating.show(.none, for: "a")
        #expect(rating.status == .like)
        await eventually { failures == 1 }
        #expect(rating.status == .dislike)
    }

    @Test func secondTapRemovesRating() {
        let rating = VideoRating { _, _ in }
        rating.reset(for: "a")
        rating.toggle(.like) {}
        rating.toggle(.like) {}
        #expect(rating.status == .none)
    }

    // MARK: Статистика

    @Test func statsAreReadable() {
        #expect(PlaybackViewModel.codec(in: "video/mp4; codecs=\"avc1.640028\"") == "avc1")
        #expect(PlaybackViewModel.codec(in: "video/mp4") == "video/mp4")
        #expect(PlaybackViewModel.speed(320_000) == "320 кбит/с")
        #expect(PlaybackViewModel.speed(-1) == nil)
    }
}
