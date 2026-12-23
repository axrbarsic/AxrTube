import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "Quality")

// MARK: - Качество видео

extension PlaybackViewModel {
    public internal(set) var availableFormats: [VideoFormat] {
        get { quality.formats }
        set { quality.formats = newValue }
    }

    public internal(set) var selectedFormat: VideoFormat? {
        get { quality.selected }
        set { quality.selected = newValue }
    }

    /// Подпись в меню: выбранное качество, а если оно не открылось, то желаемое.
    public var qualityLabel: String? {
        selectedFormat?.qualityLabel ?? (quality.wantedLabel.isEmpty ? nil : quality.wantedLabel)
    }

    public func selectFormat(_ format: VideoFormat?) {
        guard settings.policy.allowsVideo, player.currentItem != nil, parkedVideoId == nil,
              !isLoading || isQualityChangePending else { return }
        cancelPendingStreamRecovery()
        cancelStreamTransition()
        toastMessage = format?.qualityLabel ?? "Качество выбирается автоматически"
        quality.select(format)
        if statsForNerdsVisible { updateStats() }
    }

    /// Высоты, которые есть в плейлисте на самом деле. Пусто — узнать не удалось.
    func heightsOffered(by playlist: URL) async -> Set<Int> {
        var request = URLRequest(url: playlist, timeoutInterval: 8)
        // Приложению YouTube под iOS сервер мог бы отдать только 360p.
        request.allHTTPHeaderFields = CombatResolution.headers
        guard let (data, _) = try? await TrafficSession.shared.data(for: request, .streamAddress) else { return [] }
        return Set(hlsVariants(in: String(decoding: data, as: UTF8.self), address: playlist).keys)
    }
}

extension PlaybackViewModel: QualitySwitchHost {
    var streamsAudioOnlyNow: Bool { currentVideo.map(wantsAudioOnly) ?? false }

    var reloadableSource: ResolvedStream? {
        if let playingSource { return playingSource.kind == .muxed ? nil : playingSource }
        return playerInfo.flatMap(ResolvedStream.init(startup:))
    }

    func qualityDidSwitch(_ item: AVPlayerItem, at position: TimeInterval) {
        guard player.currentItem === item else { return }
        isQualityChangePending = false
        engine.finishPreparing()
        observeItemLifecycle(item)
        // Свежая перемотка важнее места, на котором началась смена качества.
        let asked = pendingSeekTarget
        let target = asked ?? savedPositionToRestore ?? position
        // Приёмник сам начинает с нуля: лишняя перемотка к нулю ему мешает.
        if asked != nil || target > 0 || !usesAirPlayRoute { seek(to: target, restoring: asked == nil) }
        requestPlaybackStart(expectedItem: item, reason: "quality ready")
        loadAudioTracks(from: item)
        applyAudioOnlyDecision()
    }

    func qualityDidFail(_ error: Error, quality wanted: AppSettings.VideoQuality, wasLimited: Bool) async {
        guard !Task.isCancelled, settings.policy.allowsVideo else { return }
        isQualityChangePending = false
        var step = QualityRecovery(after: error as NSError, quality: wanted, alreadyLimited: wasLimited)
        // Ограничить можно только плейлист, для файлов нужен другой источник.
        if step == .limitedBitrate, playingSource?.kind == .files { step = .anotherSource }
        log.notice("[quality] после отказа: \(step)")
        switch step {
        case .anotherSource:
            if let currentVideo { startSourceSearch(video: currentVideo, error: error) }
        case .automaticQuality:
            selectedFormat = nil
            toastMessage = "Это качество недоступно, включено автоматическое"
            await quality.reload(at: currentTime, quality: .auto)
        case .limitedBitrate:
            toastMessage = "Подбираю качество для этого iPhone…"
            await quality.reloadLimited(at: currentTime)
        case .giveUp:
            pendingSeekTarget = nil
            engine.fail(error)
        }
    }
}
