#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import AxrTubeCore

import PDFKit
import UIKit
import WebKit

@MainActor
struct CurrentPlaybackTranscriptPanel: View {
    @Environment(PlayerStateStore.self) var playerState
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(\.innerTubeAPI) var api
    let onDismiss: () -> Void

    var currentVideo: Video? {
        playerState.currentVideo
    }

    var body: some View {
        Group {
            if let video = currentVideo, video.localFileURL != nil {
                SavedVideoTranscriptPanel(video: video, api: api,
                    translation: playerState.vm.russianTranscriptTranslation, onDismiss: onDismiss)
            } else {
                PlayerTranscriptPanel(
                    captions: playerState.vm.captionsManager,
                    videoTitle: currentVideo?.title ?? "Текущее видео",
                    onSeek: { playerState.vm.seek(to: $0) },
                    onRetry: { playerState.vm.retryLoad() },
                    onDismiss: onDismiss
                )
            }
        }
        .preferredColorScheme(settingsStore.settings.appearance.colorScheme)
    }
}

@MainActor
struct SavedVideoTranscriptPanel: View {
    let video: Video
    let api: InnerTubeAPI
    let onDismiss: () -> Void
    @State private var transcript: SavedTranscriptModel
    @State private var retryID = 0

    init(video: Video, api: InnerTubeAPI, translation: RussianTranscriptTranslationService,
         onDismiss: @escaping () -> Void) {
        self.video = video
        self.api = api
        self.onDismiss = onDismiss
        _transcript = State(initialValue: SavedTranscriptModel(translation: translation))
    }

    var body: some View {
        PlayerTranscriptPanel(captions: transcript.captions, videoTitle: video.title,
                              onSeek: { _ in }, onRetry: { retryID += 1 }, onDismiss: onDismiss)
            .task(id: retryID) { await transcript.load(video, api: api) }
            .onDisappear { transcript.captions.reset() }
    }
}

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
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть", systemImage: "xmark", action: onDismiss)
                            .accessibilityIdentifier("player.transcript.close")
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let result, captions.transcriptBookState == .ready {
                        transcriptActions(result)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(.regularMaterial)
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
        .background(Color.clear)
    }

    private var collectingView: some View {
        VStack(spacing: 18) {
            Image(systemName: "book.pages")
                .font(.system(size: 46, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.red)
                .accessibilityHidden(true)
            ProgressView()
                .controlSize(.large)
                .accessibilityLabel(collectingTitle)
            VStack(spacing: 6) {
                Text(collectingTitle)
                    .font(.title2.weight(.semibold))
                Text(collectingDetail)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 330)
        .padding(28)
        .axrGlassSurface(cornerRadius: 24)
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
                .foregroundStyle(.secondary)
            ForEach(result.document.sections) { section in
                VStack(alignment: .leading, spacing: 16) {
                    Text(TranscriptExportPolicy.timestamp(section.startTime))
                        .font(.headline)
                        .foregroundStyle(.secondary)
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
            .axrLiquidButtonStyle(prominent: true)
            .accessibilityHint("Копирует всю готовую стенограмму одним нажатием")
            .accessibilityIdentifier("player.transcriptBook.copyAll")
            Button {
                beginFileExport(.markdown, result: result)
            } label: {
                Label("Сохранить Markdown", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .axrLiquidButtonStyle()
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
            detail: "Повторите загрузку субтитров или подготовку текста.",
            retryTitle: "Пересобрать"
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
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(retryTitle, systemImage: "arrow.clockwise", action: action)
                .frame(minWidth: 180, minHeight: 50)
                .axrLiquidButtonStyle(prominent: true)
        }
        .frame(maxWidth: .infinity, minHeight: 330)
        .padding(28)
        .axrGlassSurface(cornerRadius: 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.transcriptBook.status")
    }
}


#endif
