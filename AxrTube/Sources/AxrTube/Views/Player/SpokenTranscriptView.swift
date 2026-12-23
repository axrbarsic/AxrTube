#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Бегущая стенограмма под плеером боевого режима. Касание фразы перематывает к ней,
/// прокрутка пальцем на несколько секунд останавливает слежение.
struct SpokenTranscriptView: View {
    let vm: PlaybackViewModel

    @State private var model = SpokenTranscriptModel()
    @State private var isHeld = false
    @State private var release: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.transcript.lines.isEmpty { note } else { text }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(YTColor.chip, in: .rect(cornerRadius: 12, style: .continuous))
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .task(id: vm.currentVideo?.id) { await vm.loadSpokenTranscript() }
        .onChange(of: vm.captionsManager.captionCues, initial: true) { _, cues in model.show(cues) }
        .task(id: Pace(isPlaying: vm.isPlaying, isOnScreen: scenePhase == .active, seek: vm.pendingSeekTarget, lines: model.transcript.lines.count)) {
            // На заблокированном экране слова никто не видит.
            if scenePhase == .active { await model.follow(vm) }
        }
        .onDisappear { release?.cancel() }
        .accessibilityIdentifier("combat.spokenTranscript")
    }

    private struct Pace: Equatable {
        let isPlaying: Bool
        let isOnScreen: Bool
        let seek: Double?
        let lines: Int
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

    private func jump(to line: SpokenLine) {
        AxrHaptics.shared.perform(.seekCommit)
        release?.cancel()
        isHeld = false
        vm.seek(to: line.start)
    }

    private var note: some View {
        let (message, isBusy): (String, Bool) = switch vm.captionsManager.transcriptState {
        case .unavailable, .translationUnsupported: ("У этого ролика нет текста", false)
        case .failed, .translationRetryable: ("Текст не загрузился", false)
        case .loading, .ready: ("Текст появится, когда звук наберёт запас", true)
        default: ("Перевожу на русский", true)
        }
        return HStack(spacing: 10) {
            if isBusy { ProgressView().tint(YTColor.accent) }
            Text(message)
            if vm.captionsManager.transcriptState == .failed {
                Button("Повторить") { Task { await vm.loadSpokenTranscript() } }
                    .fontWeight(.semibold)
                    .foregroundStyle(YTColor.accent)
            }
        }
        .font(.subheadline)
        .foregroundStyle(YTColor.secondaryText)
        .multilineTextAlignment(.center)
        .padding(16)
    }
}
#endif
