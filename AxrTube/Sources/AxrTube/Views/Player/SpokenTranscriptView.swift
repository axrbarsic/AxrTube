#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Бегущая стенограмма под плеером боевого режима: резиновое полотно, море слов, монолит или спокойный список.
/// Касание фразы перематывает к ней. Список можно листать, слежение на это время замирает.
struct SpokenTranscriptView: View {
    /// Полоса под кнопками или сцена на весь экран.
    enum Place { case strip, stage }

    let vm: PlaybackViewModel
    var place = Place.strip
    /// Полосу закрыла сцена: рисовать под ней незачем.
    var isCovered = false
    /// Раскрывает полосу или закрывает сцену.
    let toggle: () -> Void

    @State private var model = SpokenTranscriptModel()
    @State private var reader = CodeReader.shared
    @State private var isHeld = false
    @State private var release: Task<Void, Never>?
    @State private var sheetFailed = false
    /// Сколько раз окно эффекта создано заново.
    @State private var attempt = 0
    @Environment(SettingsStore.self) private var store
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if showsCode { code.id(attempt) } else if model.transcript.lines.isEmpty { note } else if isSheet { sheet.id(attempt) } else { text }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(place == .strip ? YTColor.chip : YTColor.background)
        .overlay(alignment: .topTrailing) { buttons }
        .clipShape(.rect(cornerRadius: place == .strip ? 12 : 0, style: .continuous))
        // Текст загружает полоса: сцена открывается поверх неё.
        .task(id: Need(video: vm.currentVideo?.id, isText: needsText)) {
            if place == .strip, needsText { await vm.loadSpokenTranscript() }
        }
        .task(id: Pace(isPlaying: vm.isPlaying, isOnScreen: isOnScreen && showsCode, seek: nil, lines: 0)) {
            if showsCode { await reader.prepare() }
            if showsCode, isOnScreen, vm.isPlaying { await reader.read() }
        }
        .onChange(of: vm.captionsManager.captionCues, initial: true) { _, cues in model.show(cues) }
        .task(id: Pace(isPlaying: vm.isPlaying, isOnScreen: isOnScreen, seek: vm.pendingSeekTarget, lines: model.transcript.lines.count)) {
            // На заблокированном экране слова никто не видит.
            if isOnScreen { await model.follow(vm) }
        }
        .onDisappear { release?.cancel() }
        .onChange(of: isSheet, initial: true) { _, shown in
            guard !shown else { return }
            AudioDiagnostics.shared.record(source: "effects", event: "effects.calm",
                                           decision: "motion=\(reduceMotion) voiceOver=\(voiceOver) failed=\(sheetFailed)", itemID: "")
        }
        .accessibilityIdentifier(place == .strip ? "combat.spokenTranscript" : "combat.spokenStage")
    }

    private var isOnScreen: Bool { scenePhase == .active && !isCovered }

    private var buttons: some View {
        HStack(spacing: 0) {
            if isSheet, showsCode || !model.transcript.lines.isEmpty {
                button(nextIcon,
                       "Вид стенограммы: \(store.settings.transcriptStyle.displayName)", "combat.transcriptStyle") {
                    store.settings.transcriptStyle = store.settings.transcriptStyle.next
                }
            }
            button(place == .strip ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                   place == .strip ? "Стенограмма на весь экран" : "Свернуть стенограмму", "combat.spokenToggle", action: toggle)
        }
        .padding(4)
    }

    /// Значок вида, который откроется следующим.
    private var nextIcon: String {
        switch store.settings.transcriptStyle.next {
        case .sea: "sparkles"
        case .wall: "text.justify"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .sheet, .calm: "water.waves"
        }
    }

    private func button(_ icon: String, _ label: String, _ name: String, action: @escaping () -> Void) -> some View {
        let side: CGFloat = place == .strip ? 28 : 38
        return Button {
            AxrHaptics.shared.perform(.contentSelection)
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: place == .strip ? 12 : 15, weight: .bold))
                .foregroundStyle(YTColor.accent)
                .frame(width: side, height: side)
                .background(YTColor.background.opacity(0.55), in: .circle)
                .padding(4)
                .contentShape(.rect)
        }
        .buttonStyle(YTPressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(name)
    }

    private struct Need: Equatable {
        let video: String?
        let isText: Bool
    }

    /// Пока внизу бежит код, текст ролика никому не нужен: YouTube о нём не спрашиваем.
    private var needsText: Bool { store.settings.transcriptStyle != .code || !isSheet || reader.isMissing }

    /// Код выбран сам по себе или занимает место стенограммы, которой у ролика нет.
    private var showsCode: Bool {
        guard isSheet, !reader.isMissing else { return false }
        return store.settings.transcriptStyle == .code || (model.transcript.lines.isEmpty && hasNoText)
    }

    private var hasNoText: Bool {
        switch vm.captionsManager.transcriptState {
        case .unavailable, .translationUnsupported, .failed, .translationRetryable: true
        default: false
        }
    }

    private struct Pace: Equatable {
        let isPlaying: Bool
        let isOnScreen: Bool
        let seek: Double?
        let lines: Int
    }

    /// Полотно не прочитать вслух, а при «Уменьшении движения» ему нечем быть.
    private var isSheet: Bool {
        store.settings.transcriptStyle != .calm && !sheetFailed && !reduceMotion && !voiceOver
    }

    private var voice: SheetScope.Voice {
        .init(videoID: vm.currentVideo?.id ?? "", time: vm.currentTime, duration: vm.duration, isPlaying: vm.isPlaying, isVisible: isOnScreen)
    }

    @ViewBuilder private var sheet: some View {
        let pinch: (Bool) -> Void = { opens in if opens == (place == .strip) { toggle() } }
        if store.settings.transcriptStyle == .wall {
            WallScope(transcript: model.transcript, voice: voice, corner: place == .strip ? CGSize(width: 74, height: 38) : CGSize(width: 94, height: 48),
                      time: { [vm] in vm.spokenTime }, jump: jump, pinch: pinch, failed: retry)
        } else if store.settings.transcriptStyle == .sea {
            SeaScope(transcript: model.transcript, voice: voice, time: { [vm] in vm.spokenTime },
                     jump: jump, pinch: pinch, failed: retry)
        } else {
            SheetScope(script: model.transcript, line: model.line, word: model.word, voice: voice, style: place == .strip ? .strip : .stage,
                       jump: { [model] in jump(to: model.transcript.lines[$0]) }, pinch: pinch, failed: retry)
        }
    }

    /// Код приложения на том же полотне. Перематывать по нему нечего, поэтому касание только тянет резину.
    @ViewBuilder private var code: some View {
        if let tape = reader.tape {
            SheetScope(script: tape, line: reader.line, word: reader.word, voice: voice, style: place == .strip ? .codeStrip : .codeStage,
                       jump: { _ in }, pinch: { opens in if opens == (place == .strip) { toggle() } }, failed: retry)
                .overlay(alignment: .bottom) {
                    if store.settings.transcriptStyle != .code { note.background(YTColor.background.opacity(0.72), in: .capsule).padding(8) }
                }
        }
    }

    /// Эффект не нарисовал ни кадра. Две попытки начать заново, потом спокойный список: пустым место не остаётся.
    private func retry() {
        if attempt < 2 { attempt += 1 } else { sheetFailed = true }
    }

    private var text: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.transcript.lines) { line in
                        Button { jump(to: line) } label: {
                            SpokenLineText(line: line, isPast: line.id < (model.line ?? 0),
                                           word: line.id == model.line ? model.word : nil)
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .scrollIndicators(.hidden)
            .mask(fade)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { hold() }
            }
            .onChange(of: model.line, initial: true) { _, line in follow(line, scroll) }
            .onChange(of: isHeld) { _, held in if !held { follow(model.line, scroll) } }
        }
    }

    /// Строки мягко исчезают у краёв окна.
    private var fade: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                               .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func follow(_ line: Int?, _ scroll: ScrollViewProxy) {
        guard !isHeld, let line else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
            scroll.scrollTo(line, anchor: UnitPoint(x: 0.5, y: 0.35))
        }
    }

    private func hold() {
        isHeld = true
        release?.cancel()
        release = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { isHeld = false }
        }
    }

    private func jump(to line: SpokenLine) { jump(to: line.start) }

    private func jump(to time: TimeInterval) {
        AxrHaptics.shared.perform(.seekCommit)
        release?.cancel()
        isHeld = false
        vm.seek(to: time)
    }

    private var note: some View {
        let pause = CaptionSource.shared.pausedUntil?.formatted(date: .omitted, time: .shortened)
        let (message, isBusy): (String, Bool) = switch vm.captionsManager.transcriptState {
        case .unavailable, .translationUnsupported: ("У этого ролика нет текста", false)
        case .failed:
            (pause.map { "YouTube временно не отдаёт тексты. Попробую сам после \($0)" } ?? "Текст не загрузился", false)
        case .translationRetryable: ("Текст не загрузился", false)
        case .loading, .ready: ("Загружаю текст", true)
        default: ("Перевожу на русский", true)
        }
        return HStack(spacing: 10) {
            if isBusy { ProgressView().tint(YTColor.accent) }
            Text(message)
            if vm.captionsManager.transcriptState == .failed {
                Button("Повторить") { Task { await vm.retryTranscript() } }
                    .fontWeight(.semibold)
                    .foregroundStyle(YTColor.accent)
            }
        }
        .font(showsCode ? .caption : .subheadline)
        .foregroundStyle(YTColor.secondaryText)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, showsCode ? 8 : 16)
    }
}
#endif
