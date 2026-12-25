import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Promise")

/// Раз в секунду, пока ролик должен играть, сверяет обещанное с тем, что есть на самом деле.
/// На паузе не работает и заряд не тратит.
@MainActor
final class PlaybackPromises {
    private var sound = Promise("звук не идёт, хотя должен", patience: 4)
    private var opening = Promise("ролик не открывается", patience: 10)
    private var text = Promise("текст стенограммы не появился", patience: 25)
    private var task: Task<Void, Never>?
    private var video: String?
    private var position: Double?
    private var checked: Date?
    /// Сколько прошло от нажатия до звука.
    private var start: Fact?
    /// Для проверок: какое обещание нарушено.
    var onBroken: ((String) -> Void)?

    func follow(_ vm: PlaybackViewModel) {
        guard vm.isPlaying || vm.isLoading else { return stop() }
        guard task == nil else { return }
        task = Task { [weak self, weak vm] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, let vm, !Task.isCancelled else { return }
                check(vm, at: Date())
            }
        }
    }

    func opened() { start = Fact("пуск") }

    func changed(to state: PlaybackState) {
        guard let start, state.isPlaying || state.error != nil else { return }
        start.finish(isFine: state.error == nil)
        self.start = nil
    }

    private func stop() {
        task?.cancel()
        task = nil
        reset()
    }

    private func reset() {
        sound.reset()
        opening.reset()
        text.reset()
        (position, checked) = (nil, nil)
    }

    func check(_ vm: PlaybackViewModel, at now: Date) {
        // Другой ролик — другие обещания. А если прошло намного больше секунды, приложение спало.
        if video != vm.currentVideo?.id || checked.map({ now.timeIntervalSince($0) > 3 }) == true { reset() }
        (video, checked) = (vm.currentVideo?.id, now)
        let time = vm.player.currentTime().seconds, before = position
        position = time
        // Без элемента или с неизвестным временем часы тоже стоят.
        let isMoving = time.isFinite && before != time

        let isExpected = vm.isPlaying && !vm.isLoading && vm.route.allowsPlayback && !vm.isScrubbing && !vm.videoEnded && !vm.isAirPlaying
        settle(sound.check(isKept: !isExpected || isMoving, at: now), sound, vm)
        settle(opening.check(isKept: !vm.isLoading, at: now), opening, vm)
        let settings = vm.settings, isShown = settings.policy.isCombat && settings.spokenTranscript && vm.playbackSceneState == .active
        settle(text.check(isKept: !isShown || vm.captionsManager.transcriptState != .loading, at: now), text, vm)
    }

    private func settle(_ outcome: Promise.Outcome?, _ promise: Promise, _ vm: PlaybackViewModel) {
        switch outcome {
        case .broken?:
            log.error("[promise] \(promise.name) | \(Self.scene(vm))")
            onBroken?(promise.name)
        case .restored(let after)?: log.notice("[promise] прошло через \(Int(after)) с: \(promise.name)")
        case nil: break
        }
    }

    /// Всё, что было в этот миг: по одной такой строке должно быть понятно, где искать.
    static func scene(_ vm: PlaybackViewModel) -> String {
        let player = vm.player, item = player.currentItem
        let kind = switch (item?.asset as? AVURLAsset)?.url {
        case nil: "нет источника"
        case let url? where url.isFileURL: "файл"
        case let url? where url.host() == "127.0.0.1": "кэш"
        default: "сеть"
        }
        let status = switch item?.status {
        case .readyToPlay?: "готов"
        case .failed?: "отказал"
        case .unknown?: "готовится"
        default: "—"
        }
        let clock = switch player.timeControlStatus {
        case .playing: "идёт"
        case .paused: "стоит"
        case .waitingToPlayAtSpecifiedRate: "ждёт (\(player.reasonForWaitingToPlay?.rawValue ?? "?"))"
        @unknown default: "?"
        }
        let network = NetworkPathObserver.shared
        var parts = ["ролик \(vm.currentVideo?.id ?? "—")", "\(Int(vm.currentTime)) из \(Int(vm.duration)) с", "источник: \(kind), \(status)", "часы \(clock)",
                     "запас \(Int(vm.supplyAhead)) с", vm.isFullyCached ? "скачан целиком" : "скачан не весь",
                     network.isAvailable ? network.isMobile ? "платная сеть" : "сеть есть" : "сети нет",
                     vm.settings.policy.isCombat ? "боевой режим" : "обычный режим", "экран \(vm.playbackSceneState)",
                     "текст \(vm.captionsManager.transcriptState), реплик \(vm.captionsManager.captionCues.count)"]
        if let message = vm.retryStatusMessage { parts.append("на экране «\(message)»") }
        if let error = item?.error as NSError? { parts.append("ошибка \(error.domain) \(error.code)") }
        return parts.joined(separator: ", ")
    }
}
