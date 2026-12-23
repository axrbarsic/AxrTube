import Foundation
import AxrTubeCore

enum TranscriptBookFileFormat: String, CaseIterable, Sendable {
    case markdown
    case html
    case pdf

    var fileExtension: String {
        switch self {
        case .markdown: "md"
        case .html: "html"
        case .pdf: "pdf"
        }
    }
}

struct TranscriptBookExportPayload: Equatable, Sendable {
    let format: TranscriptBookFileFormat
    let filename: String
    let data: Data
}

enum TranscriptBookFileExportPolicy {
    static func payload(
        from artifacts: TranscriptBookArtifacts,
        format: TranscriptBookFileFormat
    ) throws -> TranscriptBookExportPayload {
        let sourceURL: URL
        switch format {
        case .markdown: sourceURL = artifacts.markdownURL
        case .html: sourceURL = artifacts.htmlURL
        case .pdf: sourceURL = artifacts.pdfURL
        }
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        guard !data.isEmpty else { throw TranscriptBookFailure.exportFailed }
        let filename = sourceURL.lastPathComponent
        guard sourceURL.pathExtension.lowercased() == format.fileExtension else {
            throw TranscriptBookFailure.exportFailed
        }
        return TranscriptBookExportPayload(
            format: format,
            filename: filename,
            data: data
        )
    }
}
