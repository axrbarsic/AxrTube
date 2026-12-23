import Foundation
import Observation

#if os(iOS)
import AVFoundation
import Speech
import SwiftUI
#endif

struct VoiceSearchUpdate: Sendable {
    enum End: Sendable { case finished, failed }
    var text: String?
    var end: End? = nil
}

@MainActor
protocol VoiceSearchCapture: AnyObject {
    func requestSpeechPermission() async -> Bool
    func requestMicrophonePermission() async -> Bool
    func start(onUpdate: @escaping @MainActor @Sendable (VoiceSearchUpdate) -> Void) throws
    func stop()
}

/// One sheet session owns permission requests, capture, and the silence timer.
@MainActor
@Observable
final class VoiceSearchSession {
    enum Phase { case idle, requestingPermission, listening, resultReady, denied, failed, closed }

    private(set) var phase: Phase = .idle
    private(set) var transcript = ""
    var canFinish: Bool { phase == .listening || phase == .resultReady }

    private let capture: any VoiceSearchCapture
    private let waitForSilence: @MainActor () async throws -> Void
    @ObservationIgnored private var attempt: UUID?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var submitTask: Task<Void, Never>?
    @ObservationIgnored private var onFinish: (@MainActor (String?) -> Void)?

    init(
        capture: any VoiceSearchCapture,
        waitForSilence: @escaping @MainActor () async throws -> Void = {
            try await Task.sleep(for: .seconds(1.4))
        }
    ) {
        self.capture = capture
        self.waitForSilence = waitForSilence
    }

    func start(onFinish: @escaping @MainActor (String?) -> Void) {
        guard phase == .idle || phase == .denied || phase == .failed else { return }
        let attempt = UUID()
        self.attempt = attempt
        self.onFinish = onFinish
        phase = .requestingPermission
        startTask = Task { [weak self, capture] in
            guard !Task.isCancelled else { return }
            let speechAllowed = await capture.requestSpeechPermission()
            guard !Task.isCancelled, self?.attempt == attempt else { return }
            guard speechAllowed else { self?.endAttempt(as: .denied); return }

            let microphoneAllowed = await capture.requestMicrophonePermission()
            guard !Task.isCancelled, let self, self.attempt == attempt else { return }
            self.startTask = nil
            guard microphoneAllowed else { self.endAttempt(as: .denied); return }

            self.phase = .listening
            do {
                try capture.start { [weak self] update in self?.receive(update, from: attempt) }
            } catch {
                self.endAttempt(as: .failed)
            }
        }
    }

    func finish() {
        guard canFinish, let onFinish else { return }
        let query = normalizedTranscript
        endAttempt(as: .closed)
        onFinish(query.isEmpty ? nil : query)
    }

    func cancel() {
        guard phase != .closed else { return }
        endAttempt(as: .closed)
    }

    private var normalizedTranscript: String {
        transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func receive(_ update: VoiceSearchUpdate, from attempt: UUID) {
        guard self.attempt == attempt, phase == .listening else { return }
        if let text = update.text, transcript != text {
            transcript = text
            scheduleSubmission(for: attempt)
        }
        guard let end = update.end else { return }
        if normalizedTranscript.isEmpty {
            endAttempt(as: end == .failed ? .failed : .idle)
        } else {
            // Keep the transcript available for the button or timer, not the mic.
            phase = .resultReady
            capture.stop()
        }
    }

    private func scheduleSubmission(for attempt: UUID) {
        submitTask?.cancel()
        submitTask = nil
        guard !normalizedTranscript.isEmpty else { return }
        submitTask = Task { [weak self, waitForSilence] in
            guard !Task.isCancelled else { return }
            do { try await waitForSilence() } catch { return }
            guard !Task.isCancelled, let self, self.attempt == attempt else { return }
            self.finish()
        }
    }

    private func endAttempt(as phase: Phase) {
        // Invalidate callbacks before stopping capture: Speech can report a
        // final result or cancellation error during teardown.
        attempt = nil
        startTask?.cancel()
        startTask = nil
        submitTask?.cancel()
        submitTask = nil
        onFinish = nil
        self.phase = phase
        transcript = ""
        capture.stop()
    }
}

#if os(iOS)
/// Apple Speech in Russian, using on-device recognition when supported.
@MainActor
private final class SystemVoiceSearchCapture: VoiceSearchCapture {
    private enum Failure: Error { case unavailable }

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var didConfigureAudioSession = false
    private var hasInputTap = false

    func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization {
                continuation.resume(returning: $0 == .authorized)
            }
        }
    }

    func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start(onUpdate: @escaping @MainActor @Sendable (VoiceSearchUpdate) -> Void) throws {
        guard let recognizer, recognizer.isAvailable else { throw Failure.unavailable }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        didConfigureAudioSession = true
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.unavailable }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        hasInputTap = true
        engine.prepare()
        try engine.start()

        task = recognizer.recognitionTask(with: request) { result, error in
            let update = VoiceSearchUpdate(
                text: result?.bestTranscription.formattedString,
                end: error != nil ? .failed : (result?.isFinal == true ? .finished : nil)
            )
            Task { @MainActor in onUpdate(update) }
        }
    }

    func stop() {
        if engine.isRunning { engine.stop() }
        if hasInputTap {
            hasInputTap = false
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        if didConfigureAudioSession {
            didConfigureAudioSession = false
            _ = DeviceAudioSystem.activate(reason: "voice search ended")
        }
    }
}

/// YouTube-style listening sheet: big mic, live transcript, auto-submit.
struct YTVoiceSearchSheet: View {
    let onResult: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var session = VoiceSearchSession(capture: SystemVoiceSearchCapture())

    var body: some View {
        VStack(spacing: 28) {
            HStack {
                Spacer()
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 18)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Закрыть")
            }
            Text(headline)
                .font(.system(size: 24, weight: .medium))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 90)
                .padding(.horizontal, 24)
            Spacer()
            Button {
                if session.canFinish { session.finish() } else { start() }
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(session.phase == .listening ? YTColor.brandRed : YTColor.secondaryText, in: Circle())
            }
            .accessibilityLabel(session.canFinish ? "Закончить" : "Говорить")
            .disabled(session.phase == .requestingPermission || session.phase == .closed)
            Spacer()
        }
        .foregroundStyle(YTColor.primaryText)
        .padding()
        .background(YTColor.background)
        .onAppear { start() }
        .onDisappear { session.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { close() }
        }
    }

    private var headline: String {
        switch session.phase {
        case .requestingPermission: "Подключаем микрофон…"
        case .denied: "Разрешите доступ к микрофону и распознаванию речи в Настройках"
        case .failed: "Распознавание речи сейчас недоступно"
        case .idle, .listening, .resultReady: session.transcript.isEmpty ? "Говорите…" : session.transcript
        case .closed: ""
        }
    }

    private func start() {
        // Capture only the presentation actions, not the view and its session.
        let dismiss = dismiss
        let onResult = onResult
        session.start { query in
            dismiss()
            if let query { onResult(query) }
        }
    }

    private func close() {
        session.cancel()
        dismiss()
    }
}
#endif
