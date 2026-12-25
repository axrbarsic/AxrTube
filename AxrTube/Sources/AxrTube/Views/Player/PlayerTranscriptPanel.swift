#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import AxrTubeCore

import PDFKit
import UIKit
import WebKit

struct PlayerTranscriptPanel: View {

    @Bindable var captions: CaptionsManager
    let videoTitle: String
    let onSeek: (TimeInterval) -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    @State private var exportPayload: TranscriptBookExportPayload?
    @State private var isFileExporterPresented = false
    @State private var exportFailureMessage: String?
    @State private var didCopyTranscript = false

    var result: TranscriptBookResult? { captions.transcriptBookResult }

    var body: some View {
        NavigationStack {
            bookContent
                .navigationTitle("Стенограмма")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(YTColor.background, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    // Системный заголовок не знает про «Матрицу» и остаётся белым.
                    ToolbarItem(placement: .principal) {
                        Text("Стенограмма").font(.headline).foregroundStyle(YTColor.primaryText)
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть", systemImage: "xmark", action: onDismiss)
                            .tint(YTColor.primaryText)
                            .accessibilityIdentifier("player.transcript.close")
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let result, captions.transcriptBookState == .ready {
                        transcriptActions(result)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(YTColor.background)
                            .overlay(alignment: .bottom) { YTColor.divider.frame(height: 0.5) }
                    }
                }
        }
        .accessibilityIdentifier("player.transcript.panel")
        .fileExporter(
            isPresented: $isFileExporterPresented,
            document: exportPayload.map { TranscriptBookFileDocument(data: $0.data) },
            contentType: exportPayload?.format.contentType ?? .data,
            defaultFilename: exportPayload?.filename ?? "AxrTube"
        ) { result in
            if case .failure = result {
                exportFailureMessage = "Не удалось сохранить файл. Выберите другую папку и повторите попытку."
            }
            exportPayload = nil
        }
        .alert(
            "Не удалось сохранить файл",
            isPresented: Binding(
                get: { exportFailureMessage != nil },
                set: { if !$0 { exportFailureMessage = nil } }
            )
        ) {
            Button("ОК") { exportFailureMessage = nil }
        } message: {
            Text(exportFailureMessage ?? "Повторите попытку.")
        }
    }

    @ViewBuilder
    private var bookContent: some View {
        ScrollView {
            VStack(spacing: 22) {
                switch captions.transcriptBookState {
                case .collecting:
                    collectingView
                case .ready:
                    if let result { readyCard(result) } else { failedView }
                case .unavailable:
                    unavailableView
                case .failed:
                    failedView
                }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.visible)
        .foregroundStyle(YTColor.primaryText)
        .axrScreenSurface()
        .tint(YTColor.accent)
    }

    private var collectingView: some View {
        VStack(spacing: 18) {
            Image(systemName: "book.pages")
                .font(.system(size: 46, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(YTColor.accent)
                .accessibilityHidden(true)
            ProgressView()
                .controlSize(.large)
                .tint(YTColor.accent)
                .accessibilityLabel(collectingTitle)
            VStack(spacing: 6) {
                Text(collectingTitle)
                    .font(.title2.weight(.semibold))
                Text(collectingDetail)
                    .font(.body)
                    .foregroundStyle(YTColor.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 330)
        .padding(28)
        .transcriptCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("player.transcriptBook.collecting")
    }

    private var collectingTitle: String {
        switch captions.transcriptState {
        case .translationPreparing:
            "Готовим перевод на русский"
        case .translationCurrentFragment:
            "Переводим текущий фрагмент"
        case .translationAhead:
            "Переводим дальше по ролику"
        case .translationRemaining:
            "Завершаем русскую стенограмму"
        default:
            "Собираем стенограмму"
        }
    }

    private var collectingDetail: String {
        switch captions.transcriptState {
        case .translationPreparing:
            "iPhone подготавливает встроенный системный переводчик. Английский текст не показывается."
        case .translationCurrentFragment, .translationAhead, .translationRemaining:
            "Перевод выполняется на устройстве. Полный текст появится после завершения перевода."
        default:
            "Получаем полную дорожку субтитров и убираем повторы."
        }
    }

    private func readyCard(_ result: TranscriptBookResult) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(result.document.metadata.title)
                .font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)
            Text(result.document.languageDisplayName)
                .font(.subheadline)
                .foregroundStyle(YTColor.secondaryText)
            ForEach(result.document.sections) { section in
                VStack(alignment: .leading, spacing: 16) {
                    Text(TranscriptExportPolicy.timestamp(section.startTime))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(YTColor.accent)
                    ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(verbatim: paragraph.text)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("player.transcriptBook.ready")
    }

    private func transcriptActions(_ result: TranscriptBookResult) -> some View {
        VStack(spacing: 8) {
            Button {
                UIPasteboard.general.string = result.document.searchableText
                didCopyTranscript = true
                AxrHaptics.shared.perform(.operationSucceeded)
            } label: {
                Label(didCopyTranscript ? "Скопировано" : "Копировать всё",
                      systemImage: didCopyTranscript ? "checkmark.circle.fill" : "doc.on.doc")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(TranscriptButtonStyle(isMain: true))
            .accessibilityHint("Копирует всю готовую стенограмму одним нажатием")
            .accessibilityIdentifier("player.transcriptBook.copyAll")
            Button {
                beginFileExport(.markdown, result: result)
            } label: {
                Label("Сохранить Markdown", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(TranscriptButtonStyle())
            .accessibilityIdentifier("player.transcriptBook.saveMarkdown")
        }
        .onChange(of: result.document.cacheKey) { _, _ in didCopyTranscript = false }
    }

    private func beginFileExport(
        _ format: TranscriptBookFileFormat,
        result: TranscriptBookResult
    ) {
        do {
            exportPayload = try TranscriptBookFileExportPolicy.payload(
                from: result.artifacts,
                format: format
            )
            isFileExporterPresented = true
        } catch {
            exportFailureMessage = "Не удалось подготовить Markdown. Повторите попытку."
        }
    }

    private var unavailableView: some View {
        statusView(
            icon: "captions.bubble.fill",
            title: "Стенограмма недоступна",
            detail: "У этого ролика нет русской или английской дорожки субтитров YouTube.",
            retryTitle: "Повторить"
        ) { onRetry() }
    }

    private var failedView: some View {
        if captions.transcriptState == .translationRetryable {
            statusView(
                icon: "arrow.trianglehead.2.clockwise.rotate.90",
                title: "Перевод пока не подготовлен",
                detail: "Подключитесь к сети для первой загрузки системного перевода с английского на русский. После этого перевод работает на устройстве.",
                retryTitle: "Повторить"
            ) { captions.retryRussianTranslation() }
        } else if captions.transcriptState == .translationUnsupported {
            statusView(
                icon: "exclamationmark.triangle.fill",
                title: "Системный перевод недоступен",
                detail: "На этом iPhone языковая пара с английского на русский сейчас не поддерживается.",
                retryTitle: "Проверить снова"
            ) { captions.retryRussianTranslation() }
        } else {
        statusView(
            icon: "exclamationmark.triangle.fill",
            title: "Не удалось получить стенограмму",
            detail: CaptionSource.shared.pausedUntil.map {
                "YouTube временно не отдаёт тексты. Лучше попробовать после \($0.formatted(date: .omitted, time: .shortened))."
            } ?? "Повторите загрузку субтитров или подготовку текста.",
            retryTitle: "Повторить"
        ) { if captions.transcriptState == .failed { onRetry() } else { captions.rebuildTranscriptBook() } }
        }
    }

    private func statusView(
        icon: String,
        title: String,
        detail: String,
        retryTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 42, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(YTColor.secondaryText)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.body)
                .foregroundStyle(YTColor.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(retryTitle, systemImage: "arrow.clockwise", action: action)
                .frame(minWidth: 180, minHeight: 50)
                .buttonStyle(TranscriptButtonStyle(isMain: true))
        }
        .frame(maxWidth: .infinity, minHeight: 330)
        .padding(28)
        .transcriptCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.transcriptBook.status")
    }
}
#endif
