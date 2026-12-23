import UniformTypeIdentifiers

extension TranscriptBookFileFormat {
    var contentType: UTType {
        switch self {
        case .markdown: UTType(filenameExtension: "md") ?? .plainText
        case .html: .html
        case .pdf: .pdf
        }
    }
}
