#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import AxrTubeCore
import PDFKit
import UIKit
import WebKit

struct TranscriptBookFileDocument: FileDocument {
    static let readableContentTypes: [UTType] = [
        TranscriptBookFileFormat.markdown.contentType,
        .html,
        .pdf,
    ]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw TranscriptBookFailure.exportFailed
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
#endif
