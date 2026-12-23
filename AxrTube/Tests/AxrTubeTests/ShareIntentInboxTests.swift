import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Share inbox")
struct ShareIntentInboxTests {
    private let firstID = "dQw4w9WgXcQ"
    private let secondID = "aBcDeFgH_-0"

    private func withInbox(_ test: (ShareIntentInbox, URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try test(ShareIntentInbox(directory: directory), directory)
    }

    @Test("Opening the inbox without selecting an action creates nothing")
    func inspectionIsReadOnly() throws {
        try withInbox { inbox, directory in
            let pending = try inbox.pending()
            #expect(pending.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: directory.path))
        }
    }

    @Test("Independent writes survive restart in FIFO order, without implied playback")
    func explicitActionsAndFIFO() throws {
        try withInbox { writer, directory in
            let previous = Date(timeIntervalSince1970: 10)
            let later = Date(timeIntervalSince1970: 20)
            let first = try writer.submit(.watchLater, value: firstID, createdAt: previous)
            let second = try writer.submit(.enqueueVideo, value: secondID, createdAt: later)
            let reopened = ShareIntentInbox(directory: directory)
            let pending = try reopened.pending()
            #expect(pending == [first, second])
            #expect(pending.allSatisfy { $0.kind != .openVideo })
            try reopened.acknowledge(first)
            try reopened.acknowledge(first)
            let remaining = try writer.pending()
            #expect(remaining == [second])
        }
    }

    @Test("Each stable action ID is idempotent and cannot overwrite another action")
    func stableID() throws {
        try withInbox { inbox, _ in
            let id = UUID()
            let first = try inbox.submit(.openVideo, value: firstID, id: id)
            let same = try inbox.submit(.openVideo, value: firstID, id: id)
            #expect(first == same)
            #expect(throws: ShareIntentInbox.Failure.conflictingIntent) {
                try inbox.submit(.openVideo, value: secondID, id: id)
            }
            try inbox.acknowledge(first)
            let pending = try inbox.pending()
            #expect(pending.isEmpty)
        }
    }

    @Test("Ambiguous remote side effect remains pending with its account binding")
    func retryMarker() throws {
        try withInbox { inbox, directory in
            let intent = try inbox.submit(.watchLater, value: firstID)
            try inbox.markWatchLaterAttempt(intent, accountID: "test-account")
            let pending = try ShareIntentInbox(directory: directory).pending()
            let retained = try #require(pending.first)
            #expect(retained.id == intent.id)
            #expect(retained.watchLaterAttempted == true)
            #expect(retained.watchLaterAccountID == "test-account")
            try inbox.markWatchLaterAttempt(retained, accountID: "different-account")
            let updated = try inbox.pending()
            #expect(updated.first?.watchLaterAccountID == "test-account")
        }
    }

    @Test("Link payloads are validated; RSS aliases collapse to one canonical feed")
    func inputValidation() throws {
        try withInbox { inbox, _ in
            #expect(throws: ShareIntentInbox.Failure.invalidPayload) {
                try inbox.submit(.openVideo, value: "not/a/video")
            }
            let channel = "UC" + String(repeating: "x", count: 22)
            let source = "http://m.youtube.com/channel/\(channel)?tracking=test"
            let intent = try inbox.submit(.subscribeRSS, value: source)
            #expect(intent.value == "https://www.youtube.com/feeds/videos.xml?channel_id=\(channel)")
            #expect(throws: ShareIntentInbox.Failure.invalidPayload) {
                try inbox.submit(.subscribeRSS, value: "https://example.org/feeds/videos.xml?channel_id=\(channel)")
            }
        }
    }

    @Test("Multiple independent producers do not replace a queued action")
    func concurrentProducers() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = ShareIntentInbox(directory: directory)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<24 {
                group.addTask {
                    _ = try inbox.submit(.enqueueVideo, value: "clip" + String(format: "%07d", index))
                }
            }
            try await group.waitForAll()
        }
        let pending = try inbox.pending()
        #expect(pending.count == 24)
        #expect(Set(pending.map(\.id)).count == 24)
    }
}
