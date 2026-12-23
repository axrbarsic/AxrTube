import Foundation

public enum TranscriptBookState: Equatable, Sendable {
    case collecting
    case ready
    case unavailable
    case failed
}

public struct TranscriptBookMetadata: Codable, Equatable, Sendable {
    public let videoID: String
    public let title: String
    public let channelTitle: String
    public let videoURL: URL
    public let duration: TimeInterval?

    public init(
        videoID: String,
        title: String,
        channelTitle: String,
        videoURL: URL? = nil,
        duration: TimeInterval? = nil
    ) {
        self.videoID = videoID
        self.title = title
        self.channelTitle = channelTitle
        self.videoURL = videoURL
            ?? URL(string: "https://www.youtube.com/watch?v=\(videoID)")!
        self.duration = duration
    }
}

public struct TranscriptBookParagraph: Codable, Equatable, Sendable {
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String

    public init(startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

public struct TranscriptBookSection: Codable, Equatable, Identifiable, Sendable {
    public let index: Int
    public let startTime: TimeInterval
    public let paragraphs: [TranscriptBookParagraph]

    public init(index: Int, startTime: TimeInterval, paragraphs: [TranscriptBookParagraph]) {
        self.index = index
        self.startTime = startTime
        self.paragraphs = paragraphs
    }

    public var id: String { TranscriptBookPolicy.anchor(for: startTime) }
}

public struct TranscriptBookDocument: Codable, Equatable, Sendable {
    public let formatterVersion: Int
    public let cacheKey: String
    public let metadata: TranscriptBookMetadata
    public let captionTrackID: String
    public let languageCode: String
    public let generatedAt: Date
    public let sourceCueCount: Int
    public let sections: [TranscriptBookSection]

    public init(
        formatterVersion: Int,
        cacheKey: String,
        metadata: TranscriptBookMetadata,
        captionTrackID: String,
        languageCode: String,
        generatedAt: Date,
        sourceCueCount: Int,
        sections: [TranscriptBookSection]
    ) {
        self.formatterVersion = formatterVersion
        self.cacheKey = cacheKey
        self.metadata = metadata
        self.captionTrackID = captionTrackID
        self.languageCode = languageCode
        self.generatedAt = generatedAt
        self.sourceCueCount = sourceCueCount
        self.sections = sections
    }

    public var languageDisplayName: String {
        switch TranscriptBookPolicy.baseLanguage(languageCode) {
        case "ru": "Русский"
        case "en": "English"
        default: languageCode
        }
    }

    public var duration: TimeInterval {
        max(metadata.duration ?? 0, sections.last?.paragraphs.last?.endTime ?? 0)
    }

    public var paragraphCount: Int {
        sections.reduce(0) { $0 + $1.paragraphs.count }
    }

    public var safeBaseFilename: String {
        let language = TranscriptBookPolicy.baseLanguage(languageCode).uppercased()
        return TranscriptExportPolicy.safeFilename("\(metadata.title) - \(language)")
    }

    public var markdown: String {
        TranscriptBookPolicy.markdown(for: self)
    }

    public var html: String {
        TranscriptBookPolicy.html(for: self)
    }

    public var searchableText: String {
        TranscriptBookPolicy.searchableText(for: self)
    }
}

public struct TranscriptBookRequest: Equatable, Sendable {
    public let metadata: TranscriptBookMetadata
    public let captionTrackID: String
    public let languageCode: String
    public let cues: [CaptionCue]
    public let forceRebuild: Bool

    public init(
        metadata: TranscriptBookMetadata,
        captionTrackID: String,
        languageCode: String,
        cues: [CaptionCue],
        forceRebuild: Bool = false
    ) {
        self.metadata = metadata
        self.captionTrackID = captionTrackID
        self.languageCode = languageCode
        self.cues = CaptionTranscriptPolicy.normalizedCues(cues)
        self.forceRebuild = forceRebuild
    }
}

public struct TranscriptBookArtifacts: Equatable, Sendable {
    public let markdownURL: URL
    public let htmlURL: URL
    public let pdfURL: URL
    public let pageCount: Int

    public init(markdownURL: URL, htmlURL: URL, pdfURL: URL, pageCount: Int) {
        self.markdownURL = markdownURL
        self.htmlURL = htmlURL
        self.pdfURL = pdfURL
        self.pageCount = pageCount
    }
}

public struct TranscriptBookResult: Equatable, Sendable {
    public let document: TranscriptBookDocument
    public let artifacts: TranscriptBookArtifacts
    public let wasCached: Bool

    public init(
        document: TranscriptBookDocument,
        artifacts: TranscriptBookArtifacts,
        wasCached: Bool
    ) {
        self.document = document
        self.artifacts = artifacts
        self.wasCached = wasCached
    }
}

public enum TranscriptBookFailure: Error, Equatable, Sendable {
    case noCaptions
    case unsupportedLanguage
    case invalidDocument
    case exportFailed
}
