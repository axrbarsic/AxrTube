import CoreGraphics
import CoreText
import Foundation
import AxrTubeCore

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

struct TranscriptBookPDFRenderer: Sendable {
    private let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
    private let horizontalMargin: CGFloat = 58
    private let topMargin: CGFloat = 72
    private let bottomMargin: CGFloat = 62

    func render(document: TranscriptBookDocument, to url: URL) throws -> Int {
        guard let consumer = CGDataConsumer(url: url as CFURL) else {
            throw TranscriptBookFailure.exportFailed
        }
        var mediaBox = pageRect
        let metadata: [CFString: Any] = [
            kCGPDFContextTitle: document.metadata.title,
            kCGPDFContextAuthor: document.metadata.channelTitle,
            kCGPDFContextSubject: "Стенограмма видео, \(document.languageDisplayName)",
            kCGPDFContextCreator: "AxrTube",
        ]
        guard let context = CGContext(
            consumer: consumer,
            mediaBox: &mediaBox,
            metadata as CFDictionary
        ) else {
            throw TranscriptBookFailure.exportFailed
        }

        drawCover(document: document, context: context)
        var pageNumber = 1

        let attributed = makeAttributedBody(document)
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let bodyRect = CGRect(
            x: horizontalMargin,
            y: bottomMargin,
            width: pageRect.width - horizontalMargin * 2,
            height: pageRect.height - topMargin - bottomMargin
        )
        var location = 0
        while location < attributed.length {
            pageNumber += 1
            context.beginPDFPage([
                kCGPDFContextMediaBox as String: pageRect,
                kCGPDFContextTitle as String: document.metadata.title,
            ] as CFDictionary)
            drawHeader(document: document, pageNumber: pageNumber, context: context)
            let path = CGPath(rect: bodyRect, transform: nil)
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: location, length: 0),
                path,
                nil
            )
            CTFrameDraw(frame, context)
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else {
                context.endPDFPage()
                context.closePDF()
                throw TranscriptBookFailure.exportFailed
            }
            location += visible.length
            let linkRect = CGRect(
                x: horizontalMargin,
                y: 24,
                width: pageRect.width - horizontalMargin * 2,
                height: 22
            )
            context.setURL(document.metadata.videoURL as CFURL, for: linkRect)
            context.endPDFPage()
        }
        context.closePDF()
        guard pageNumber > 0 else { throw TranscriptBookFailure.exportFailed }
        return pageNumber
    }

    private func drawCover(document: TranscriptBookDocument, context: CGContext) {
        context.beginPDFPage([
            kCGPDFContextMediaBox as String: pageRect,
            kCGPDFContextTitle as String: document.metadata.title,
        ] as CFDictionary)
        context.setFillColor(bookPageColor.cgColor)
        context.fill(pageRect)

        let card = CGRect(x: 42, y: 124, width: pageRect.width - 84, height: pageRect.height - 176)
        context.setFillColor(bookSurfaceColor.cgColor)
        context.addPath(CGPath(roundedRect: card, cornerWidth: 28, cornerHeight: 28, transform: nil))
        context.fillPath()

        context.setFillColor(bookAccentSoftColor.cgColor)
        context.fillEllipse(in: CGRect(x: pageRect.width - 210, y: pageRect.height - 170, width: 180, height: 180))
        context.setFillColor(bookAccentColor.cgColor)
        context.addPath(CGPath(roundedRect: CGRect(x: 70, y: pageRect.height - 116, width: 16, height: 30), cornerWidth: 5, cornerHeight: 5, transform: nil))
        context.fillPath()

        drawText(
            NSAttributedString(
                string: "AxrTube  Книга стенограммы",
                attributes: [
                    .font: BookFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: bookAccentColor,
                ]
            ),
            in: CGRect(x: 98, y: pageRect.height - 117, width: 360, height: 34),
            context: context
        )

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byWordWrapping
        titleStyle.lineSpacing = 2
        drawText(
            NSAttributedString(
                string: document.metadata.title.isEmpty ? "Стенограмма" : document.metadata.title,
                attributes: [
                    .font: BookFont.systemFont(ofSize: 34, weight: .bold),
                    .foregroundColor: bookLabelColor,
                    .paragraphStyle: titleStyle,
                ]
            ),
            in: CGRect(x: 70, y: 480, width: pageRect.width - 140, height: 185),
            context: context
        )

        let meta = [
            document.metadata.channelTitle,
            "Язык: \(document.languageDisplayName)",
            "Длительность: \(TranscriptExportPolicy.timestamp(document.duration))",
            "Создано: \(ISO8601DateFormatter().string(from: document.generatedAt))",
        ].joined(separator: "\n")
        let metaStyle = NSMutableParagraphStyle()
        metaStyle.lineSpacing = 6
        drawText(
            NSAttributedString(
                string: meta,
                attributes: [
                    .font: BookFont.systemFont(ofSize: 12, weight: .medium),
                    .foregroundColor: bookSecondaryLabelColor,
                    .paragraphStyle: metaStyle,
                ]
            ),
            in: CGRect(x: 70, y: 345, width: pageRect.width - 140, height: 110),
            context: context
        )

        let contents = document.sections.prefix(8).map {
            "Раздел \($0.index + 1)     \(TranscriptExportPolicy.timestamp($0.startTime))"
        }.joined(separator: "\n")
        drawText(
            NSAttributedString(
                string: "Оглавление\n\(contents)",
                attributes: [
                    .font: BookFont.systemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: bookLabelColor,
                ]
            ),
            in: CGRect(x: 70, y: 192, width: pageRect.width - 140, height: 125),
            context: context
        )

        let sourceRect = CGRect(x: 70, y: 142, width: pageRect.width - 140, height: 30)
        drawText(
            NSAttributedString(
                string: "Открыть исходное видео",
                attributes: [
                    .font: BookFont.systemFont(ofSize: 10.5, weight: .semibold),
                    .foregroundColor: bookAccentColor,
                ]
            ),
            in: sourceRect,
            context: context
        )
        context.setURL(document.metadata.videoURL as CFURL, for: sourceRect)
        context.endPDFPage()
    }

    private func drawText(_ text: NSAttributedString, in rect: CGRect, context: CGContext) {
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let frame = CTFramesetterCreateFrame(
            framesetter,
            CFRange(location: 0, length: text.length),
            CGPath(rect: rect, transform: nil),
            nil
        )
        CTFrameDraw(frame, context)
    }

    private func makeAttributedBody(_ document: TranscriptBookDocument) -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        append(
            "Оглавление",
            to: result,
            font: BookFont.systemFont(ofSize: 23, weight: .bold),
            color: bookLabelColor,
            spacingAfter: 12
        )
        for section in document.sections {
            append(
                "Раздел \(section.index + 1)   \(TranscriptExportPolicy.timestamp(section.startTime))",
                to: result,
                font: BookFont.systemFont(ofSize: 11.5, weight: .medium),
                color: bookAccentColor,
                spacingAfter: 6
            )
        }
        append("", to: result, font: BookFont.systemFont(ofSize: 8), spacingAfter: 18)

        for section in document.sections {
            append(
                "Раздел \(section.index + 1)   \(TranscriptExportPolicy.timestamp(section.startTime))",
                to: result,
                font: BookFont.systemFont(ofSize: 19, weight: .semibold),
                color: bookAccentColor,
                spacingBefore: 16,
                spacingAfter: 11
            )
            for paragraph in section.paragraphs {
                append(
                    TranscriptExportPolicy.timestamp(paragraph.startTime),
                    to: result,
                    font: BookFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
                    color: bookSecondaryLabelColor,
                    spacingAfter: 4
                )
                append(
                    paragraph.text,
                    to: result,
                    font: BookFont.systemFont(ofSize: 12.2),
                    color: bookLabelColor,
                    lineSpacing: 4.2,
                    spacingAfter: 13
                )
            }
        }
        append(
            "Исходное видео\n\(document.metadata.videoURL.absoluteString)",
            to: result,
            font: BookFont.systemFont(ofSize: 10.5, weight: .medium),
            color: bookSecondaryLabelColor,
            spacingBefore: 20,
            spacingAfter: 8
        )
        return result
    }

    private func append(
        _ text: String,
        to result: NSMutableAttributedString,
        font: BookFont,
        color: BookColor = bookLabelColor,
        lineSpacing: CGFloat = 0,
        spacingBefore: CGFloat = 0,
        spacingAfter: CGFloat = 0
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.paragraphSpacingBefore = spacingBefore
        paragraph.paragraphSpacing = spacingAfter
        paragraph.lineBreakMode = .byWordWrapping
        result.append(NSAttributedString(
            string: text + "\n",
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ]
        ))
    }

    private func drawHeader(
        document: TranscriptBookDocument,
        pageNumber: Int,
        context: CGContext
    ) {
        let header = NSAttributedString(
            string: "AxrTube   \(document.metadata.title)",
            attributes: [
                .font: BookFont.systemFont(ofSize: 8.5, weight: .medium),
                .foregroundColor: bookSecondaryLabelColor,
            ]
        )
        context.textPosition = CGPoint(x: horizontalMargin, y: pageRect.height - 40)
        CTLineDraw(CTLineCreateWithAttributedString(header), context)

        let footer = NSAttributedString(
            string: "Страница \(pageNumber)   ·   \(document.metadata.videoURL.absoluteString)",
            attributes: [
                .font: BookFont.systemFont(ofSize: 8),
                .foregroundColor: bookSecondaryLabelColor,
            ]
        )
        context.textPosition = CGPoint(x: horizontalMargin, y: 31)
        CTLineDraw(CTLineCreateWithAttributedString(footer), context)
    }
}
