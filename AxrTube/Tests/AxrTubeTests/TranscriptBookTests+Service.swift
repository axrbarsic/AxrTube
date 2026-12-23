import Foundation
import PDFKit
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

extension TranscriptBookTests {
    @Test("Markdown cache works without PDF and rejects corrupt files")
    func cacheLifecycle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptBookCache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = TranscriptBookService(baseDirectory: directory)

        let first = try await service.prepare(request())
        let cached = try await service.prepare(request())
        #expect(!first.wasCached)
        #expect(cached.wasCached)
        #expect(first.document.cacheKey == cached.document.cacheKey)
        #expect(FileManager.default.fileExists(atPath: cached.artifacts.markdownURL.path))
        #expect(!FileManager.default.fileExists(atPath: cached.artifacts.htmlURL.path))
        #expect(!FileManager.default.fileExists(atPath: cached.artifacts.pdfURL.path))
        #expect(await service.cachedTranscript(videoID: "spoken-video") != nil)
        #expect(await service.cachedTranscript(videoID: "another-video") == nil)

        let changedTrack = try await service.prepare(request(trackID: "ru-revised"))
        #expect(!changedTrack.wasCached)
        #expect(changedTrack.document.cacheKey != first.document.cacheKey)

        let failing = TranscriptBookService(
            baseDirectory: directory,
            pdfRenderer: { _, _ in throw TranscriptBookFailure.exportFailed }
        )
        let rebuilt = try await failing.prepare(request(force: true))
        #expect(!rebuilt.wasCached)
        let preserved = try await service.prepare(request())
        #expect(preserved.wasCached)
        #expect(preserved.document == rebuilt.document)
        try Data("broken".utf8).write(to: preserved.artifacts.markdownURL)
        let repaired = try await service.prepare(request())
        #expect(!repaired.wasCached)
        #expect(try String(contentsOf: repaired.artifacts.markdownURL, encoding: .utf8) == repaired.document.markdown)
    }

    @Test("A separate transcript writer cannot delete a fresh staging directory")
    func preservesFreshStagingDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptStaging-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let activeStage = directory.appendingPathComponent(".staging-active", isDirectory: true)
        let orphanStage = directory.appendingPathComponent(".staging-orphan", isDirectory: true)
        try FileManager.default.createDirectory(at: activeStage, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: orphanStage, withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-48 * 60 * 60)],
            ofItemAtPath: orphanStage.path
        )
        _ = try await TranscriptBookService(baseDirectory: directory).prepare(request())
        #expect(FileManager.default.fileExists(atPath: activeStage.path))
        #expect(!FileManager.default.fileExists(atPath: orphanStage.path))
    }

    @Test("Independent preparations converge and legacy archives migrate their lookup lazily")
    func sharedWriterAndLegacyLookup() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptLookup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = TranscriptBookService(baseDirectory: directory)
        let reader = TranscriptBookService(baseDirectory: directory)
        async let first = writer.prepare(request())
        async let second = reader.prepare(request())
        let (one, two) = try await (first, second)
        #expect(one.document == two.document)
        #expect(one.wasCached != two.wasCached)

        let lookup = one.artifacts.markdownURL.deletingLastPathComponent().appendingPathComponent(".lookup-v1.json")
        try FileManager.default.removeItem(at: lookup)
        #expect(await reader.cachedTranscript(videoID: "spoken-video")?.document == one.document)
        #expect(FileManager.default.fileExists(atPath: lookup.path))

        let foreign = try await writer.prepare(request(videoID: "other-video"))
        try Data("corrupt".utf8).write(to: foreign.artifacts.markdownURL)
        #expect(await reader.cachedTranscript(videoID: "spoken-video")?.document == one.document)
        #expect(await reader.cachedTranscript(videoID: "other-video") == nil)
    }

    @Test("Markdown produces a durable complete UTF-8 file payload")
    func portableFilePayloads() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptBookPortable-\(UUID().uuidString)", isDirectory: true)
        let savedDirectory = directory.appendingPathComponent("Saved", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = TranscriptBookService(baseDirectory: directory.appendingPathComponent("Cache"))
        let result = try await service.prepare(request())
        try FileManager.default.createDirectory(at: savedDirectory, withIntermediateDirectories: true)

        for format in [TranscriptBookFileFormat.markdown] {
            let payload = try TranscriptBookFileExportPolicy.payload(
                from: result.artifacts,
                format: format
            )
            #expect(!payload.data.isEmpty)
            #expect(payload.filename.hasSuffix(".\(format.fileExtension)"))
            let savedURL = savedDirectory.appendingPathComponent(payload.filename)
            try payload.data.write(to: savedURL, options: .atomic)
            #expect(try Data(contentsOf: savedURL) == payload.data)
        }

        let cached = try await service.prepare(request())
        #expect(cached.wasCached)
        for format in [TranscriptBookFileFormat.markdown] {
            #expect(try !TranscriptBookFileExportPolicy.payload(
                from: cached.artifacts,
                format: format
            ).data.isEmpty)
        }
    }

    @Test("Offline transcript restore is isolated from other items")
    @MainActor func offlineTranscriptRestore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptRestore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try await TranscriptBookService(baseDirectory: directory).prepare(request())
        let manager = CaptionsManager(cueLoader: { _ in
            Issue.record("Cached transcript must not fetch captions")
            return []
        })
        let identity = manager.beginPlaybackItem("spoken-video")
        #expect(manager.restoreTranscript(result, for: identity))
        #expect(manager.transcriptBookState == .ready)
        #expect(manager.transcriptBookResult?.document == result.document)
        let next = manager.beginPlaybackItem("different-video")
        #expect(!manager.restoreTranscript(result, for: identity))
        #expect(!manager.restoreTranscript(result, for: next))
        #expect(manager.transcriptBookResult == nil)
    }
}
