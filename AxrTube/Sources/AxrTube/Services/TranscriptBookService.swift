import Foundation
import AxrTubeCore

actor TranscriptBookService {
    typealias PDFRenderer = @Sendable (TranscriptBookDocument, URL) throws -> Int

    private struct Manifest: Codable, Equatable {
        let formatterVersion: Int
        let cacheKey: String
        let pageCount: Int
        let document: TranscriptBookDocument
    }

    private struct Lookup: Codable {
        let formatterVersion: Int
        let cacheKey: String
        let videoID: String
        let generatedAt: Date
    }

    /// The legacy manifest can provide the lookup fields without decoding all
    /// of its captions, sections and paragraphs into Swift objects.
    private struct LegacyLookup: Decodable {
        struct Header: Decodable {
            struct Metadata: Decodable { let videoID: String }
            let metadata: Metadata
            let generatedAt: Date
        }
        let formatterVersion: Int
        let cacheKey: String
        let document: Header
    }

    // Panels and player models can instantiate their own service against the
    // same directory. Keep replacement, lookups and cleanup coordinated.
    private static let storageLock = NSLock()
    private static let staleStagingAge: TimeInterval = 24 * 60 * 60
    private static let lookupFile = ".lookup-v1.json"

    private let fileManager: FileManager
    private let baseDirectory: URL
    private let pdfRenderer: PDFRenderer

    init(
        baseDirectory: URL? = nil,
        fileManager: FileManager = .default,
        pdfRenderer: @escaping PDFRenderer = { document, url in
            try TranscriptBookPDFRenderer().render(document: document, to: url)
        }
    ) {
        self.fileManager = fileManager
        self.baseDirectory = baseDirectory ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("AxrTube/TranscriptBooks", isDirectory: true)
        self.pdfRenderer = pdfRenderer
    }

    func prepare(_ request: TranscriptBookRequest) throws -> TranscriptBookResult {
        let candidate = try TranscriptBookPolicy.makeDocument(request: request)
        return try Self.storageLock.withLock {
            try prepare(candidate, forceRebuild: request.forceRebuild)
        }
    }

    private func prepare(_ candidate: TranscriptBookDocument, forceRebuild: Bool) throws -> TranscriptBookResult {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let finalDirectory = baseDirectory.appendingPathComponent(candidate.cacheKey, isDirectory: true)
        if !forceRebuild, let cached = try cachedResult(at: finalDirectory, key: candidate.cacheKey) {
            return cached
        }
        cleanupOrphanedStagingDirectories()

        let staging = baseDirectory.appendingPathComponent(
            ".staging-\(candidate.cacheKey)-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            let markdownURL = staging.appendingPathComponent(candidate.safeBaseFilename)
                .appendingPathExtension("md")
            let manifestURL = staging.appendingPathComponent("manifest.json")
            try Data(candidate.markdown.utf8).write(to: markdownURL, options: .atomic)
            // Markdown is the only newly generated export. Keep legacy paths in
            // the manifest model so previously saved documents remain readable.
            let pageCount = 0
            let manifest = Manifest(
                formatterVersion: TranscriptBookPolicy.formatterVersion,
                cacheKey: candidate.cacheKey,
                pageCount: pageCount,
                document: candidate
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(manifest).write(to: manifestURL, options: .atomic)
            try writeLookup(
                Lookup(
                    formatterVersion: manifest.formatterVersion,
                    cacheKey: manifest.cacheKey,
                    videoID: candidate.metadata.videoID,
                    generatedAt: candidate.generatedAt
                ),
                at: staging
            )

            if fileManager.fileExists(atPath: finalDirectory.path) {
                _ = try fileManager.replaceItemAt(
                    finalDirectory,
                    withItemAt: staging,
                    backupItemName: nil,
                    options: [.usingNewMetadataOnly]
                )
            } else {
                try fileManager.moveItem(at: staging, to: finalDirectory)
            }
            guard let result = try cachedResult(at: finalDirectory, key: candidate.cacheKey) else {
                throw TranscriptBookFailure.exportFailed
            }
            return TranscriptBookResult(
                document: result.document,
                artifacts: result.artifacts,
                wasCached: false
            )
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    func cachedTranscript(videoID: String) -> TranscriptBookResult? {
        Self.storageLock.withLock { cachedTranscriptLocked(videoID: videoID) }
    }

    private func cachedTranscriptLocked(videoID: String) -> TranscriptBookResult? {
        let directories = (try? fileManager.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles
        )) ?? []
        let candidates = directories.compactMap { directory -> (URL, Lookup)? in
            guard (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                  let lookup = readLookup(at: directory), lookup.videoID == videoID
            else { return nil }
            return (directory, lookup)
        }.sorted { $0.1.generatedAt > $1.1.generatedAt }

        for (directory, lookup) in candidates {
            if let result = try? cachedResult(at: directory, key: lookup.cacheKey),
               result.document.metadata.videoID == videoID {
                return result
            }
        }
        return nil
    }

    private func writeLookup(_ lookup: Lookup, at directory: URL) throws {
        let data = try JSONEncoder().encode(lookup)
        try data.write(to: directory.appendingPathComponent(Self.lookupFile), options: .atomic)
    }

    private func readLookup(at directory: URL) -> Lookup? {
        let key = directory.lastPathComponent
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: directory.appendingPathComponent(Self.lookupFile)),
           let lookup = try? decoder.decode(Lookup.self, from: data),
           lookup.formatterVersion == TranscriptBookPolicy.formatterVersion,
           lookup.cacheKey == key {
            return lookup
        }
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let legacy = try? decoder.decode(LegacyLookup.self, from: data),
              legacy.formatterVersion == TranscriptBookPolicy.formatterVersion,
              legacy.cacheKey == key
        else { return nil }
        let lookup = Lookup(
            formatterVersion: legacy.formatterVersion, cacheKey: key,
            videoID: legacy.document.metadata.videoID, generatedAt: legacy.document.generatedAt
        )
        try? writeLookup(lookup, at: directory)
        return lookup
    }

    private func cachedResult(at directory: URL, key: String) throws -> TranscriptBookResult? {
        let manifestURL = directory.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.formatterVersion == TranscriptBookPolicy.formatterVersion,
              manifest.cacheKey == key, manifest.document.cacheKey == key else { return nil }
        let markdownURL = directory.appendingPathComponent(manifest.document.safeBaseFilename)
            .appendingPathExtension("md")
        let htmlURL = directory.appendingPathComponent(manifest.document.safeBaseFilename)
            .appendingPathExtension("html")
        let pdfURL = directory.appendingPathComponent(manifest.document.safeBaseFilename)
            .appendingPathExtension("pdf")
        guard let markdownData = try? Data(contentsOf: markdownURL),
              !markdownData.isEmpty,
              String(data: markdownData, encoding: .utf8) == manifest.document.markdown
        else { return nil }
        return TranscriptBookResult(
            document: manifest.document,
            artifacts: TranscriptBookArtifacts(
                markdownURL: markdownURL,
                htmlURL: htmlURL,
                pdfURL: pdfURL,
                pageCount: manifest.pageCount
            ),
            wasCached: true
        )
    }

    private func cleanupOrphanedStagingDirectories() {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .contentModificationDateKey]
        let cutoff = Date().addingTimeInterval(-Self.staleStagingAge)
        let contents = (try? fileManager.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: Array(keys)
        )) ?? []
        for url in contents where url.lastPathComponent.hasPrefix(".staging-") {
            if let values = try? url.resourceValues(forKeys: keys),
               values.isDirectory == true,
               let modified = values.contentModificationDate, modified < cutoff {
                try? fileManager.removeItem(at: url)
            }
        }
    }
}
