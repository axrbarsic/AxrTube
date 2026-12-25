import Foundation
import Observation

private let log = AppLog(category: "Text")

/// Текст ролика: строка субтитров поверх видео, стенограмма и книга из неё.
///
/// Русская дорожка YouTube берётся как есть, английская сначала переводится на телефоне.
/// Стенограмма готовится и при выключенных субтитрах: `selectedCaption` решает только,
/// видна ли строка поверх видео.
@MainActor @Observable
public final class CaptionsManager {
    public typealias CueLoader = @Sendable (URL) async throws -> [CaptionCue]
    public typealias TranslationProgress = @Sendable (RussianTranscriptTranslationUpdate) -> Void
    public typealias RussianTranscriptLoader = @MainActor @Sendable (
        RussianTranscriptRequest, @escaping TranslationProgress
    ) async throws -> RussianTranscriptResult
    public typealias RussianTranscriptPriorityUpdater = @MainActor @Sendable (TimeInterval) -> Void
    public typealias TranscriptBookLoader = @MainActor @Sendable (TranscriptBookRequest) async throws -> TranscriptBookResult

    // MARK: Что видно на экране

    public var availableCaptions: [CaptionTrack] = []
    public var selectedCaption: CaptionTrack?
    public internal(set) var captionCues: [CaptionCue] = []
    public internal(set) var currentCaptionCue: CaptionCue?
    public internal(set) var transcriptState = CaptionTranscriptState.loading {
        didSet {
            guard transcriptState != oldValue else { return }
            log.notice("[text] \(oldValue) → \(transcriptState), реплик \(captionCues.count)")
            if transcriptState == .loading { textFact = Fact("стенограмма") } else {
                textFact?.finish(isFine: transcriptState != .failed)
                textFact = nil
            }
        }
    }
    public internal(set) var transcriptSource: TranscriptSource?
    public internal(set) var transcriptBookState = TranscriptBookState.collecting
    public internal(set) var transcriptBookResult: TranscriptBookResult?
    public internal(set) var russianTranscriptTelemetry: RussianTranscriptTelemetry?
    public private(set) var activePlaybackIdentity: CaptionPlaybackIdentity?

    // MARK: Работа

    @ObservationIgnored private var textFact: Fact?
    @ObservationIgnored private(set) var captionFetchTask: Task<Void, Never>?
    @ObservationIgnored var russianTranslationTask: Task<Void, Never>?
    @ObservationIgnored var transcriptBookTask: Task<Void, Never>?
    /// Номера попыток: сообщение о ходе перевода может прийти уже после его отмены.
    @ObservationIgnored var russianTranslationGeneration: UInt64 = 0
    @ObservationIgnored var transcriptBookGeneration: UInt64 = 0
    @ObservationIgnored private var playbackGeneration: UInt64 = 0

    @ObservationIgnored var loadedTrackID: String?
    @ObservationIgnored var sourceTrackLanguageCode = ""
    @ObservationIgnored var sourceCues: [CaptionCue] = []
    @ObservationIgnored var transcriptBookMetadata: TranscriptBookMetadata?
    @ObservationIgnored var lastTranslationPriorityTime: TimeInterval = 0

    private let loadCues: CueLoader
    let russianTranscriptLoader: RussianTranscriptLoader?
    private let prioritizeTranslation: RussianTranscriptPriorityUpdater?
    let transcriptBookLoader: TranscriptBookLoader?

    public init(
        cueLoader: @escaping CueLoader = { try await CaptionSource.shared.cues($0) },
        russianTranscriptLoader: RussianTranscriptLoader? = nil,
        russianTranscriptPriorityUpdater: RussianTranscriptPriorityUpdater? = nil,
        transcriptBookLoader: TranscriptBookLoader? = nil
    ) {
        loadCues = cueLoader
        self.russianTranscriptLoader = russianTranscriptLoader
        prioritizeTranslation = russianTranscriptPriorityUpdater
        self.transcriptBookLoader = transcriptBookLoader
    }

    // MARK: Смена ролика

    public func reset() {
        forgetText()
        (availableCaptions, selectedCaption, transcriptBookMetadata) = ([], nil, nil)
        activePlaybackIdentity = nil
    }

    @discardableResult
    public func beginPlaybackItem(_ id: String, bookMetadata: TranscriptBookMetadata? = nil) -> CaptionPlaybackIdentity {
        reset()
        playbackGeneration += 1
        let identity = CaptionPlaybackIdentity(itemID: id, generation: playbackGeneration)
        activePlaybackIdentity = identity
        transcriptBookMetadata = bookMetadata ?? TranscriptBookMetadata(videoID: id, title: "Стенограмма", channelTitle: "")
        return identity
    }

    /// Останавливает загрузку, перевод и книгу; уже показанный текст остаётся.
    public func cancel() {
        captionFetchTask?.cancel()
        captionFetchTask = nil
        stopTranslation()
        stopBook()
    }

    func stopTranslation() {
        russianTranslationGeneration += 1
        russianTranslationTask?.cancel()
        russianTranslationTask = nil
    }

    func stopBook() {
        transcriptBookGeneration += 1
        transcriptBookTask?.cancel()
        transcriptBookTask = nil
    }

    private func forgetText() {
        cancel()
        (loadedTrackID, sourceTrackLanguageCode, sourceCues, lastTranslationPriorityTime) = (nil, "", [], 0)
        (transcriptSource, russianTranscriptTelemetry) = (nil, nil)
        showNothing(.loading, book: .collecting)
    }

    private func showNothing(_ state: CaptionTranscriptState, book: TranscriptBookState) {
        (captionCues, currentCaptionCue, transcriptBookResult) = ([], nil, nil)
        (transcriptState, transcriptBookState) = (state, book)
    }

    // MARK: Дорожки

    /// Готовая стенограмма открывается без сети и без ролика.
    @discardableResult
    public func restoreTranscript(_ saved: TranscriptBookResult, for identity: CaptionPlaybackIdentity) -> Bool {
        guard identity == activePlaybackIdentity, saved.document.metadata.videoID == identity.itemID else { return false }
        (transcriptBookResult, transcriptState, transcriptBookState) = (saved, .ready, .ready)
        return true
    }

    /// `preferredLanguage` — прошлый выбор пользователя; `nil` означает, что субтитры выключены.
    @discardableResult
    public func applyAvailableCaptions(
        _ tracks: [CaptionTrack], for identity: CaptionPlaybackIdentity,
        preferredLanguage: String?, currentTime: TimeInterval = 0
    ) -> Bool {
        guard identity == activePlaybackIdentity else { return false }
        availableCaptions = tracks
        guard let track = TranscriptBookPolicy.preferredTrack(in: tracks) else {
            selectedCaption = nil
            showNothing(.unavailable, book: .unavailable)
            return true
        }
        selectedCaption = preferredLanguage == nil ? nil : track
        load(track, at: currentTime)
        return true
    }

    @discardableResult
    public func failCaptionMetadata(for identity: CaptionPlaybackIdentity) -> Bool {
        guard identity == activePlaybackIdentity else { return false }
        forgetText()
        (availableCaptions, selectedCaption, transcriptSource) = ([], nil, .youtubeCaptions)
        showNothing(.failed, book: .failed)
        return true
    }

    /// `nil` убирает строку с видео, стенограмма остаётся.
    public func selectCaption(_ track: CaptionTrack?, currentTime: TimeInterval = 0) {
        selectedCaption = track
        if let track { load(track, at: currentTime) }
    }

    private func load(_ track: CaptionTrack, at time: TimeInterval) {
        guard loadedTrackID != track.id else { return updateCaptionCue(for: time) }
        forgetText()
        (loadedTrackID, sourceTrackLanguageCode, transcriptSource) = (track.id, track.languageCode, .youtubeCaptions)
        lastTranslationPriorityTime = max(0, time)
        captionFetchTask = Task { [weak self, loadCues] in
            let answer: Result<[CaptionCue], any Error>
            do { answer = .success(CaptionTranscriptPolicy.normalizedCues(try await loadCues(track.baseURL))) } catch { answer = .failure(error) }
            guard let self, !Task.isCancelled else { return }
            switch answer {
            case .success(let cues): show(cues, from: track)
            case .failure: failLoading()
            }
        }
    }

    /// Дорожка не считается загруженной, чтобы повторный выбор попробовал ещё раз.
    private func failLoading() {
        loadedTrackID = nil
        showNothing(.failed, book: .failed)
    }

    private func show(_ cues: [CaptionCue], from track: CaptionTrack) {
        sourceCues = cues
        let isReadable = !cues.isEmpty && ["ru", "en"].contains(TranscriptBookPolicy.baseLanguage(track.languageCode))
        let language = isReadable
            ? RussianTranscriptPolicy.resolvedSourceLanguage(cues: cues, trackLanguageCode: track.languageCode)
            : .ambiguous
        switch language {
        case .russian:
            (captionCues, transcriptState) = (cues, .ready)
            updateCaptionCue(for: lastTranslationPriorityTime)
            startTranscriptBookBuild(cues: cues, languageCode: "ru", forceRebuild: false)
        case .english:
            startRussianTranslation(currentTime: lastTranslationPriorityTime)
        case .ambiguous:
            showNothing(.unavailable, book: .unavailable)
        }
    }

    // MARK: Текущая строка

    /// Пока идёт перевод, он начинается с того места, которое сейчас смотрят.
    public func updateCaptionCue(for time: TimeInterval) {
        if time.isFinite, !isTranslationActive {
            lastTranslationPriorityTime = max(0, time)
        } else if time.isFinite, abs(time - lastTranslationPriorityTime) >= 0.75 {
            lastTranslationPriorityTime = max(0, time)
            prioritizeTranslation?(lastTranslationPriorityTime)
        }
        let cue = CaptionTranscriptPolicy.activeCueIndex(in: captionCues, at: time).map { captionCues[$0] }
        if cue != currentCaptionCue { currentCaptionCue = cue }
    }
}
