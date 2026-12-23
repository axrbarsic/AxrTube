import AVFoundation
import Foundation
import Testing
@testable import AxrTube

@Suite("Состояние плеера") @MainActor
struct PlaybackStateTests {
    private let engine = PlaybackEngine()

    @Test func spinnerKeepsThePlayCommandUntilTheItemIsReady() {
        engine.prepare()
        #expect(engine.state.isPreparing && !engine.state.isPlaying)
        engine.start(rate: 1, immediately: false)
        #expect(engine.state.isPreparing && engine.state.isPlaying)
        engine.finishPreparing()
        #expect(!engine.state.isPreparing && engine.state.isPlaying)
        engine.pause()
        #expect(!engine.state.isPlaying)
    }

    /// Поиск другого источника во время игры не должен забыть, что ролик играл.
    @Test func searchingWhilePlayingRemembersIntent() {
        engine.start(rate: 1, immediately: false)
        engine.prepare()
        engine.finishPreparing()
        #expect(engine.state.isPlaying)
        engine.prepare()
        engine.pause()
        engine.finishPreparing()
        #expect(!engine.state.isPlaying)
    }

    @Test func failureExcludesSpinnerAndPlaybackAndEndsWithANewAttempt() {
        engine.prepare()
        engine.start(rate: 1, immediately: false)
        engine.fail(PlaybackTransportError.streamStalled)
        #expect(!engine.state.isPreparing && !engine.state.isPlaying)
        #expect(engine.player.rate == 0)
        engine.pause()
        engine.finishPreparing()
        #expect(engine.state.error as? PlaybackTransportError == .streamStalled)
        engine.prepare()
        #expect(engine.state.error == nil && engine.state.isPreparing)
    }

    @Test func stopForgetsTheFailure() {
        engine.fail(PlaybackTransportError.failedWhilePlaying)
        engine.stop()
        #expect(engine.state.error == nil && !engine.state.isPlaying && !engine.state.isPreparing)
    }
}
