import Foundation
import Testing
@testable import AxrTube

@Suite("Voice search session") @MainActor
struct VoiceSearchSessionTests {
    @Test("Dismissal with text cancels auto-submit and ignores late recognition")
    func dismissalDiscardsSpeech() async throws {
        let capture = Capture()
        let silence = Gate()
        let session = VoiceSearchSession(capture: capture, waitForSilence: silence.wait)
        var queries: [String?] = []
        defer { session.cancel(); silence.releaseAll() }

        session.start { queries.append($0) }
        try await waitUntil { session.phase == .listening }
        capture.emit(.init(text: "незавершённый запрос"))
        try await waitUntil { silence.pending == 1 }
        session.cancel()
        silence.releaseAll()
        capture.emit(.init(text: "запоздавшие слова", end: .finished))
        try await waitUntil { silence.completed == 1 }

        #expect(session.phase == .closed)
        #expect(session.transcript.isEmpty)
        #expect(!capture.isRecording)
        #expect(capture.releases == 1)
        #expect(queries.isEmpty)
    }

    @Test("Manual Finish consumes a pending auto-submit exactly once")
    func manualCompletionWinsTimer() async throws {
        let capture = Capture()
        let silence = Gate()
        let session = VoiceSearchSession(capture: capture, waitForSilence: silence.wait)
        var queries: [String?] = []
        defer { session.cancel(); silence.releaseAll() }

        session.start { queries.append($0) }
        try await waitUntil { session.phase == .listening }
        capture.emit(.init(text: "  ручной поиск\n"))
        try await waitUntil { silence.pending == 1 }
        session.finish()
        session.finish()
        session.cancel()
        silence.releaseAll()
        try await waitUntil { silence.completed == 1 }

        #expect(queries == ["ручной поиск"])
        #expect(capture.releases == 1)
        #expect(!capture.isRecording)
    }

    @Test("Only the latest silence timer can submit")
    func newestTranscriptWinsTimer() async throws {
        let capture = Capture()
        let silence = Gate()
        let session = VoiceSearchSession(capture: capture, waitForSilence: silence.wait)
        var queries: [String?] = []
        defer { session.cancel(); silence.releaseAll() }

        session.start { queries.append($0) }
        try await waitUntil { session.phase == .listening }
        capture.emit(.init(text: "короткая"))
        try await waitUntil { silence.pending == 1 }
        capture.emit(.init(text: "длинная фраза", end: .finished))
        try await waitUntil { silence.pending == 2 }
        #expect(session.phase == .resultReady)
        #expect(!capture.isRecording)

        silence.releaseFirst()
        try await waitUntil { silence.completed == 1 }
        #expect(queries.isEmpty)
        #expect(session.phase == .resultReady)
        silence.releaseFirst()
        try await waitUntil { session.phase == .closed }
        session.finish()

        #expect(queries == ["длинная фраза"])
        #expect(capture.releases == 1)
    }

    @Test("Closing during speech permission does not start the microphone request")
    func lateSpeechPermissionIsIgnored() async throws {
        let capture = Capture()
        let prompt = Gate()
        capture.speechPrompt = prompt
        let session = VoiceSearchSession(capture: capture)
        var completions = 0
        defer { session.cancel(); prompt.releaseAll() }

        session.start { _ in completions += 1 }
        session.start { _ in completions += 1 }
        try await waitUntil { prompt.pending == 1 }
        session.cancel()
        prompt.releaseAll()
        try await waitUntil { prompt.completed == 1 }

        #expect(session.phase == .closed)
        #expect(capture.speechRequests == 1)
        #expect(capture.microphoneRequests == 0)
        #expect(capture.startCalls == 0)
        #expect(completions == 0)
    }

    @Test("Closing during microphone permission does not activate the audio engine")
    func lateMicrophonePermissionIsIgnored() async throws {
        let capture = Capture()
        let prompt = Gate()
        capture.microphonePrompt = prompt
        let session = VoiceSearchSession(capture: capture)
        var completions = 0
        defer { session.cancel(); prompt.releaseAll() }

        session.start { _ in completions += 1 }
        try await waitUntil { prompt.pending == 1 }
        session.cancel()
        prompt.releaseAll()
        try await waitUntil { prompt.completed == 1 }

        #expect(session.phase == .closed)
        #expect(capture.microphoneRequests == 1)
        #expect(capture.startCalls == 0)
        #expect(completions == 0)
    }

    @Test("A stale recognition callback cannot affect a retried attempt")
    func staleRecognitionCannotAffectRetry() async throws {
        let capture = Capture()
        let silence = Gate()
        let session = VoiceSearchSession(capture: capture, waitForSilence: silence.wait)
        var queries: [String?] = []
        defer { session.cancel(); silence.releaseAll() }

        session.start { queries.append($0) }
        try await waitUntil { session.phase == .listening }
        capture.emit(.init(text: nil, end: .failed))
        #expect(session.phase == .failed)
        session.start { queries.append($0) }
        try await waitUntil { capture.startCalls == 2 }
        capture.emit(.init(text: "старый запрос", end: .finished), attempt: 0)
        #expect(session.transcript.isEmpty)
        #expect(session.phase == .listening)
        capture.emit(.init(text: "новый запрос"), attempt: 1)
        session.finish()

        #expect(queries == ["новый запрос"])
    }

    @Test("Finish without words dismisses without a query and can only happen once")
    func manualFinishWithNoSpeech() async throws {
        let capture = Capture()
        let session = VoiceSearchSession(capture: capture)
        var completions: [String?] = []
        defer { session.cancel() }

        session.start { completions.append($0) }
        try await waitUntil { session.phase == .listening }
        capture.emit(.init(text: " \n"))
        session.finish()
        session.finish()

        #expect(completions == [nil])
        #expect(capture.releases == 1)
    }

    private func waitUntil(_ ready: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while !ready(), clock.now < deadline {
            try await clock.sleep(for: .milliseconds(1))
        }
        try #require(ready())
    }
}

/// Can deliver a mock OS result even after the client canceled its Task.
@MainActor
private final class Gate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var completed = 0
    var pending: Int { waiters.count }

    func wait() async {
        await withCheckedContinuation { waiters.append($0) }
        completed += 1
    }

    func releaseFirst() {
        waiters.removeFirst().resume()
    }

    func releaseAll() {
        while !waiters.isEmpty { releaseFirst() }
    }
}

@MainActor
private final class Capture: VoiceSearchCapture {
    private typealias UpdateHandler = @MainActor @Sendable (VoiceSearchUpdate) -> Void
    var speechPrompt: Gate?
    var microphonePrompt: Gate?
    private(set) var speechRequests = 0
    private(set) var microphoneRequests = 0
    private(set) var releases = 0
    private(set) var isRecording = false
    private var handlers: [UpdateHandler] = []
    var startCalls: Int { handlers.count }

    func requestSpeechPermission() async -> Bool {
        speechRequests += 1
        await speechPrompt?.wait()
        return true
    }

    func requestMicrophonePermission() async -> Bool {
        microphoneRequests += 1
        await microphonePrompt?.wait()
        return true
    }

    func start(onUpdate: @escaping @MainActor @Sendable (VoiceSearchUpdate) -> Void) throws {
        isRecording = true
        handlers.append(onUpdate)
    }

    func stop() {
        if isRecording { releases += 1 }
        isRecording = false
    }

    func emit(_ update: VoiceSearchUpdate, attempt: Int? = nil) {
        handlers[attempt ?? (handlers.count - 1)](update)
    }
}
