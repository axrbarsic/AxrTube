import AVFoundation
import AxrTubeCore

private let routeLog = AppLog(category: "Route")

/// Кому сейчас принадлежит звук: нам, звонку, другому приложению или никому.
/// Единственное место, где решается, можно ли продолжать после прерывания и смены
/// маршрута. Главное правило: звук, ушедший с приёмника AirPlay, не начинает
/// играть с динамика телефона, пока пользователь сам не нажал Play.
@MainActor
final class RouteController {
    let audio: any AudioSystem
    let engine: PlaybackEngine
    weak var host: (any RouteHost)?

    var interruption = AudioInterruptionStateMachine()
    /// Сколько раз звук вернулся сам; повторное «ended» не должно его увеличить.
    var automaticResumeCount: UInt = 0
    var retryDelays: [Duration] = [.milliseconds(120), .milliseconds(300), .milliseconds(650)]
    /// Реклама в чужой ленте мелькает на секунду, это не повод рвать звук.
    var silenceHintDelay: Duration = .milliseconds(1500)
    /// Столько ждём, не окажется ли пауза началом прерывания.
    var pauseClassificationDelay: Duration = .milliseconds(700)

    /// Новый адрес кэша, если его сервер пришлось перезапустить.
    var revive: @Sendable (URL) async -> URL? = { await HLSCachingProxy.shared.revivedPlaybackURL(for: $0) }

    var resumeTask: Task<Void, Never>?
    var verificationTask: Task<Void, Never>?
    var pauseClassification: (id: UUID, task: Task<Void, Never>)?
    var backgroundTime: Int?
    /// Не больше одной пересборки элемента на поколение, иначе цикл.
    var repairedGeneration: UInt?
    var recentStall: AirPlayStall?
    private var silenceHintTask: Task<Void, Never>?
    /// Такое прерывание может не прислать «ended»: его закрывает возврат маршрута.
    private var routeDisconnectedGeneration: UInt?
    private(set) var lostAirPlayDuringInterruption = false

    init(audio: any AudioSystem, engine: PlaybackEngine) {
        self.audio = audio
        self.engine = engine
        audio.onEvent = { [weak self] in self?.handle($0) }
    }

    var player: AVPlayer { engine.player }
    var generation: UInt { interruption.generation }
    var isInterrupted: Bool { interruption.isHandling }
    var allowsPlayback: Bool { interruption.allowsAutomaticPlayback }
    var hasAirPlayAudio: Bool { audio.airPlayPort != nil }
    var isClassifyingPause: Bool { pauseClassification != nil }

    /// iOS выбирает приёмник раньше, чем AVPlayer передаст ему элемент.
    var isExternal: Bool {
        player.isExternalPlaybackActive || hasAirPlayAudio
    }

    func handle(_ event: AudioSystemEvent) {
        switch event {
        case .interruptionBegan(let disconnected): began(.systemInterruption, routeDisconnected: disconnected)
        case .interruptionEnded(let shouldResume): ended(.systemInterruption, shouldResume: shouldResume)
        case .silenceHintBegan: silenceHintBegan()
        case .silenceHintEnded: silenceHintEnded()
        case .routeChanged(let change): routeChanged(change)
        case .mediaServicesLost: mediaServicesLost()
        case .mediaServicesReset: mediaServicesReset()
        }
    }

    /// Прекращает всё, что могло бы включить звук позже.
    func cancelPendingWork() {
        resumeTask?.cancel()
        verificationTask?.cancel()
        cancelPauseClassification()
        endBackgroundTime()
    }

    func observeOutput() {
        interruption.observeExternalOutput(port: audio.airPlayPort)
    }

    func activateSession(reason: String) -> Bool {
        observeOutput()
        return audio.activate(reason: reason, mixing: wantsMixing)
    }

    func refreshMixing() {
        guard !isInterrupted, !interruption.mediaServicesAreLost else { return }
        audio.applyMixing(wantsMixing)
    }

    private var wantsMixing: Bool {
        AirPlayAudioMixingPolicy.allowsMixing(
            preferenceEnabled: host?.prefersAirPlayMixing == true,
            airPlayOutputActive: hasAirPlayAudio,
            usesDefaultRouteSharing: audio.usesDefaultRouteSharing
        )
    }

    // MARK: - Прерывания

    private func began(_ source: AudioInterruptionStateMachine.Source, routeDisconnected: Bool = false) {
        observeOutput()
        host?.noteAirPlayTimelineTransition()
        if source == .systemInterruption {
            host?.suspendAirPlayLocalReturn()
            if host?.isAirPlaying == true || isExternal {
                interruption.noteExternalRouteLoss(port: audio.airPlayPort)
            }
        }
        resumeTask?.cancel()
        cancelPauseClassification()
        let before = interruption.diagnosticSummary
        let action = interruption.sourceBegan(
            source, wasPlaying: engine.state.isPlaying || player.rate > 0, externalPort: audio.airPlayPort)
        if source == .systemInterruption {
            routeDisconnectedGeneration = routeDisconnected ? generation : nil
        }
        record("interruption.transition", "\(before) -> \(interruption.diagnosticSummary) action=\(action)")
        // Второе «began» не должно затереть запись о том, что звук шёл.
        guard action == .pauseAndYield else {
            if !allowsPlayback { engine.pause() }
            return
        }
        host?.routeWillPause()
        // Поиск источника не отменяется: звук он не включит, а без него
        // крутилка осталась бы навсегда. Сессию система уже погасила сама.
        engine.pause()
    }

    private func ended(_ source: AudioInterruptionStateMachine.Source, shouldResume: Bool) {
        let before = interruption.diagnosticSummary
        let action = interruption.sourceEnded(
            source, shouldResume: shouldResume, externalOutputIsAbsent: audio.airPlayPort == nil)
        record("interruption.transition", "\(before) -> \(interruption.diagnosticSummary) action=\(action)")
        guard action != .ignore else { return }
        endBackgroundTime()
        resumeTask?.cancel()
        routeDisconnectedGeneration = nil
        if action == .rebuildGraphAndResume {
            resumeAfterInterruption(generation: generation, reason: "interruption ended")
        } else {
            engine.pause()
        }
    }

    private func silenceHintBegan() {
        // Пользователь разрешил смешивание: просьбу пропускаем, прерывание — никогда.
        if host?.prefersAirPlayMixing == true,
           hasAirPlayAudio || (player.isExternalPlaybackActive && audio.usesIndependentRouteSharing) {
            record("airplay.secondaryHint.skipped", "preference")
            return
        }
        silenceHintTask?.cancel()
        silenceHintTask = Task { [weak self, silenceHintDelay] in
            try? await Task.sleep(for: silenceHintDelay)
            guard !Task.isCancelled, let self else { return }
            self.silenceHintTask = nil
            self.began(.secondaryAudioHint)
        }
    }

    /// Просьба о тишине, пришедшая до нажатия «Пуск», уже не важна: иначе она заглушила бы звук после него.
    func dropPendingSilenceHint() {
        guard let pending = silenceHintTask else { return }
        pending.cancel()
        silenceHintTask = nil
        record("secondaryHint.dropped", "user play")
    }

    private func silenceHintEnded() {
        if let pending = silenceHintTask {
            pending.cancel()
            silenceHintTask = nil
            record("secondaryHint.ignored", "shorter than \(silenceHintDelay)")
            return
        }
        ended(.secondaryAudioHint, shouldResume: true)
    }

    /// Конец просьбы о тишине теряется, пока приложение в фоне (Apple QA1882).
    /// На экране спрашиваем систему напрямую; настоящее прерывание так не закрыть.
    func retireMissedSilenceHint() -> Bool {
        guard audio.appIsActive, let action = interruption.reconcileAirPlaySecondaryHint(
            stillSilenced: audio.otherAudioWantsSilence, externalPort: audio.airPlayPort
        ) else { return false }
        record("airplay.secondaryHint.foreground", "live hint cleared: \(action)")
        if action == .rebuildGraphAndResume {
            resumeAfterInterruption(generation: generation, reason: "foreground: AirPlay secondary hint cleared")
        }
        return true
    }

    // MARK: - Маршрут

    private func routeChanged(_ change: RouteChange) {
        let previous = change.previousAirPlayPort
        let port = audio.airPlayPort
        let wasExternal = previous != nil || host?.isAirPlaying == true || isExternal
        let lostOutput = change.kind == .deviceLost || change.kind == .noSuitableRoute
        if let previous, port == nil { interruption.noteExternalRouteLoss(port: previous) }
        observeOutput()
        if wasExternal { host?.noteAirPlayTimelineTransition() }
        if lostOutput, wasExternal, port == nil || (previous != nil && port != previous) {
            host?.suspendAirPlayLocalReturn()
            interruption.noteExternalRouteLoss(port: previous)
        }
        lostAirPlayDuringInterruption = !isExternal
            && (lostAirPlayDuringInterruption || (wasExternal && isInterrupted))
        host?.routeWillPause()
        host?.reconcileAirPlayRoute()
        refreshMixing()
        record("route.settled", "\(change.kind) airplay=\(port != nil) wasExternal=\(wasExternal)")
        switch change.kind {
        case .deviceAdded, .wake, .configuration: routeBecameAvailable(change.kind, wasExternal: wasExternal)
        case .deviceLost, .noSuitableRoute: routeBecameUnavailable(change)
        case .other: break
        }
    }

    private func routeBecameAvailable(_ kind: RouteChange.Kind, wasExternal: Bool) {
        if kind == .deviceAdded, !wasExternal, !interruption.externalRouteWasLost,
           routeDisconnectedGeneration == generation, isInterrupted {
            // Наушники вернулись после диктовки, «ended» не будет. Для телевизора
            // этого мало: его прерывание закрывает только система или пользователь.
            routeDisconnectedGeneration = nil
            if interruption.sourceEnded(.systemInterruption, shouldResume: false) == .rebuildGraphAndResume {
                resumeAfterInterruption(generation: generation, reason: "route restored after microphone capture")
            }
        } else if interruption.externalRouteWasLost, interruption.pendingSystemResume,
                  interruption.mayResumeOnOutput(externalPort: audio.airPlayPort),
                  resumeTask?.isCancelled != false {
            resumeAfterInterruption(generation: generation, reason: "receiver returned after interruption")
        } else if !AirPlayRoutePausePolicy.preservePauseWindow(
            airPlay: hasAirPlayAudio, ready: player.currentItem?.status == .readyToPlay,
            paused: player.timeControlStatus == .paused && player.rate == 0,
            playingIntent: engine.state.isPlaying, pendingPause: isClassifyingPause
        ) {
            _ = interruption.routeBecameAvailable()
        }
        host?.routeDidSettle()
    }

    /// Сессию не гасим: так советует Apple, и новый маршрут не ждёт включения.
    private func routeBecameUnavailable(_ change: RouteChange) {
        guard !isInterrupted else { return }
        let wasPlaying = engine.state.isPlaying || player.rate > 0
        host?.stopStallWork()
        resumeTask?.cancel()
        verificationTask?.cancel()
        _ = interruption.routeBecameUnavailable(
            wasPlaying: wasPlaying,
            previousExternalPort: change.kind == .deviceLost ? change.previousAirPlayPort : nil,
            currentExternalPort: audio.airPlayPort
        )
        engine.pause()
        routeLog.notice("[route] output lost, staying paused")
    }

    // MARK: - Медиаслужбы

    private func mediaServicesLost() {
        host?.routeWillPause()
        cancelPendingWork()
        _ = interruption.mediaServicesLost(wasPlaying: engine.state.isPlaying || player.rate > 0)
        engine.pause()
        record("mediaServices.lost", "pause")
    }

    private func mediaServicesReset() {
        cancelPendingWork()
        let action = interruption.mediaServicesReset()
        engine.pause()
        _ = audio.configure(reason: "media services reset")
        record("mediaServices.reset", "\(action)")
        if action == .rebuildGraphAndStayPaused {
            reinstallItem(reason: "media services reset", resume: false)
        }
    }

    func forgetAirPlayLoss() { lostAirPlayDuringInterruption = false }

    func record(_ event: String, _ decision: String) {
        #if canImport(UIKit)
        AudioDiagnostics.shared.record(event: event, decision: decision, player: player,
                                       recoveryGeneration: generation, itemID: host?.selectedVideoID)
        #endif
    }
}
