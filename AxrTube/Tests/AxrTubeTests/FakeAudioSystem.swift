import AVFoundation
import Foundation
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Звуковая система, которой управляет тест: приёмник, прерывания, отказы.
@MainActor
final class FakeAudioSystem: AudioSystem {
    var onEvent: (@MainActor (AudioSystemEvent) -> Void)?
    var airPlayPort: String?
    var hasOutput = true
    var usesDefaultRouteSharing = true
    var usesIndependentRouteSharing = false
    var otherAudioWantsSilence = false
    var appIsActive = true
    /// Ответ системы на включение сессии; номер попытки считается с единицы.
    var allowsActivation: @MainActor (Int) -> Bool = { _ in true }

    private(set) var activations = 0
    private(set) var configurations = 0
    private(set) var deactivations = 0
    private(set) var isMixing = false
    private(set) var backgroundTimes: Set<Int> = []

    func startObserving() {}
    func configure(reason: String) -> Bool { configurations += 1; return true }
    func activate(reason: String, mixing: Bool) -> Bool {
        activations += 1
        isMixing = mixing
        return allowsActivation(activations)
    }
    func deactivate(reason: String) { deactivations += 1 }
    func applyMixing(_ mixing: Bool) { isMixing = mixing }
    func beginBackgroundTime(onExpiry: @escaping @MainActor () -> Void) -> Int? {
        let id = (backgroundTimes.max() ?? 0) + 1
        backgroundTimes.insert(id)
        expiry = onExpiry
        return id
    }
    func endBackgroundTime(_ id: Int) { backgroundTimes.remove(id) }
    private var expiry: (@MainActor () -> Void)?
    func expireBackgroundTime() { expiry?() }

    func send(_ event: AudioSystemEvent) { onEvent?(event) }

    /// Маршрут меняется раньше, чем приходит уведомление о нём.
    func moveRoute(to port: String?, _ kind: RouteChange.Kind) {
        let previous = airPlayPort
        airPlayPort = port
        send(.routeChanged(RouteChange(kind: kind, previousAirPlayPort: previous)))
    }
}

/// Плеер с настоящим коротким файлом: часы идут, сеть не нужна.
@MainActor
struct RouteFixture {
    let audio = FakeAudioSystem()
    let vm: PlaybackViewModel
    let item: AVPlayerItem
    var route: RouteController { vm.route }

    init(position: TimeInterval = 5, receiver: String? = nil) async throws {
        var settings = AppSettings()
        settings.historyState = .disabled
        settings.autoplayEnabled = false
        vm = PlaybackViewModel(settings: settings, audio: audio)
        vm.player.isMuted = true
        vm.route.retryDelays = [.zero, .zero]
        vm.route.silenceHintDelay = .milliseconds(40)
        vm.route.pauseClassificationDelay = .milliseconds(40)
        guard let url = Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a") else {
            throw CocoaError(.fileNoSuchFile)
        }
        item = AVPlayerItem(url: url)
        let video = Video(id: "route-fixture", title: "Fixture", channelTitle: "Fixture")
        vm.currentVideo = video
        vm.route.interruption.selectedItem()
        vm.engine.install(item)
        try await wait { [item] in item.status == .readyToPlay }
        await item.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        audio.airPlayPort = receiver
        vm.reconcileAirPlayRoute()
        vm.requestPlaybackStart(reason: "fixture")
    }

    func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() {
            guard ContinuousClock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Даёт отложенной работе время сделать то, чего она делать не должна.
    func settle() async { try? await Task.sleep(for: .milliseconds(120)) }

    func close() {
        vm.route.userPause(reason: "fixture closed")
        vm.engine.install(nil)
    }
}
