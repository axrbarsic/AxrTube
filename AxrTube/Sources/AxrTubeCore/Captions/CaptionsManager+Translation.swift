import Foundation

/// Книга из текста ролика и перевод английской дорожки на русский.
extension CaptionsManager {
    // MARK: Книга

    public func rebuildTranscriptBook() {
        let isTranslated = transcriptSource == .appleTranslation && !captionCues.isEmpty
        let cues = isTranslated ? captionCues : sourceCues
        guard !cues.isEmpty else { return }
        startTranscriptBookBuild(cues: cues, languageCode: isTranslated ? "ru" : sourceTrackLanguageCode, forceRebuild: true)
    }

    func startTranscriptBookBuild(cues: [CaptionCue], languageCode: String, forceRebuild: Bool) {
        stopBook()
        transcriptBookResult = nil
        guard let build = transcriptBookLoader, let metadata = transcriptBookMetadata, let track = loadedTrackID else {
            transcriptBookState = .failed
            return
        }
        transcriptBookState = .collecting
        let request = TranscriptBookRequest(
            metadata: metadata, captionTrackID: track, languageCode: languageCode, cues: cues, forceRebuild: forceRebuild
        )
        let attempt = transcriptBookGeneration
        transcriptBookTask = Task { [weak self] in
            let answer: Result<TranscriptBookResult, any Error>
            do { answer = .success(try await build(request)) } catch { answer = .failure(error) }
            guard let self, attempt == transcriptBookGeneration else { return }
            transcriptBookTask = nil
            switch answer {
            case .success(let book): (transcriptBookResult, transcriptBookState) = (book, .ready)
            case .failure(is CancellationError): break
            case .failure(TranscriptBookFailure.noCaptions): transcriptBookState = .unavailable
            case .failure: transcriptBookState = .failed
            }
        }
    }

    // MARK: Перевод

    public func retryRussianTranslation() {
        if !sourceCues.isEmpty { startRussianTranslation(currentTime: lastTranslationPriorityTime) }
    }

    var isTranslationActive: Bool {
        switch transcriptState {
        case .translationPreparing, .translationCurrentFragment, .translationAhead, .translationRemaining: true
        default: false
        }
    }

    func startRussianTranslation(currentTime: TimeInterval) {
        stopTranslation()
        stopBook()
        (captionCues, currentCaptionCue, transcriptBookResult) = ([], nil, nil)
        lastTranslationPriorityTime = currentTime
        guard let translate = russianTranscriptLoader, let video = activePlaybackIdentity?.itemID, let track = loadedTrackID else {
            (transcriptState, transcriptBookState) = (.translationUnsupported, .failed)
            return
        }
        (transcriptSource, transcriptState, transcriptBookState) = (.appleTranslation, .translationPreparing, .collecting)
        let request = RussianTranscriptRequest(
            videoID: video, sourceTrackID: track, sourceCues: sourceCues, sourceLanguageCode: "en",
            sourceHash: RussianTranscriptPolicy.sourceHash(cues: sourceCues), playbackTime: currentTime
        )
        let attempt = russianTranslationGeneration
        russianTranslationTask = Task { [weak self] in
            let answer: Result<RussianTranscriptResult, any Error>
            do {
                answer = .success(try await translate(request) { update in
                    Task { @MainActor in
                        guard let self, attempt == self.russianTranslationGeneration else { return }
                        self.follow(update)
                    }
                })
            } catch { answer = .failure(error) }
            guard let self, attempt == russianTranslationGeneration else { return }
            // Сообщение о ходе работы могло застрять в очереди и не должно заменить итог.
            russianTranslationGeneration += 1
            russianTranslationTask = nil
            finishTranslation(answer)
        }
    }

    private func finishTranslation(_ answer: Result<RussianTranscriptResult, any Error>) {
        switch answer {
        case .success(let translation) where translation.cues.isEmpty:
            (captionCues, transcriptState, transcriptBookState) = ([], .unavailable, .unavailable)
        case .success(let translation) where RussianTranscriptPolicy.languageEvidence(in: translation.cues) != .english:
            (captionCues, transcriptState) = (translation.cues, .ready)
            startTranscriptBookBuild(cues: translation.cues, languageCode: "ru", forceRebuild: false)
        case .failure(is CancellationError):
            return
        case .failure(RussianTranscriptFailure.preparationDeclinedOrOffline):
            (captionCues, transcriptState, transcriptBookState) = ([], .translationRetryable, .failed)
        case .failure(RussianTranscriptFailure.unsupportedLanguagePair):
            (captionCues, transcriptState, transcriptBookState) = ([], .translationUnsupported, .failed)
        case .success, .failure:
            (captionCues, transcriptState, transcriptBookState) = ([], .failed, .failed)
        }
        updateCaptionCue(for: lastTranslationPriorityTime)
    }

    private func follow(_ update: RussianTranscriptTranslationUpdate) {
        switch update {
        case .stage(let stage):
            transcriptState = stage.transcriptState
        case .translated(let cues, let stage):
            guard RussianTranscriptPolicy.languageEvidence(in: cues) != .english else { return }
            (captionCues, transcriptState) = (CaptionTranscriptPolicy.normalizedCues(cues), stage.transcriptState)
            updateCaptionCue(for: lastTranslationPriorityTime)
        case .telemetry(let telemetry):
            russianTranscriptTelemetry = telemetry
        }
    }
}

private extension RussianTranscriptTranslationStage {
    var transcriptState: CaptionTranscriptState {
        switch self {
        case .preparingAssets: .translationPreparing
        case .translatingCurrentFragment: .translationCurrentFragment
        case .translatingAhead: .translationAhead
        case .translatingRemaining: .translationRemaining
        }
    }
}
