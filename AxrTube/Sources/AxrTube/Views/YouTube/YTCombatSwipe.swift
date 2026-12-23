#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Свайпы по карточке боевого режима. Вправо — открыть стенограмму,
/// влево — скачать звук заранее. Ролик при этом не запускается.
struct YTCombatSwipe: ViewModifier {
    let video: Video
    /// Палец ведёт карточку: касание в этот момент не должно открыть ролик.
    @Binding var isSwiping: Bool

    /// Сколько нужно провести, чтобы действие сработало.
    private static let threshold: CGFloat = 84

    @State private var shift: CGFloat = 0
    @State private var isArmed = false
    @State private var showsTranscript = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background(YTColor.background)
            .offset(x: shift)
            .background { if shift != 0 { hint } }
            .clipped()
            .gesture(HorizontalPan(onChange: follow, onEnd: finish))
            .accessibilityAction(named: "Открыть стенограмму") { showsTranscript = true }
            .accessibilityAction(named: "Скачать звук", download)
            .fullScreenCover(isPresented: $showsTranscript) {
                VideoTranscriptCover(video: video) { showsTranscript = false }
            }
    }

    private var hint: some View {
        let opensTranscript = shift > 0
        return Label(opensTranscript ? "Стенограмма" : "Скачать звук",
                     systemImage: opensTranscript ? "text.quote" : "arrow.down.circle.fill")
            .labelStyle(YTSwipeLabelStyle())
            .foregroundStyle(isArmed ? YTColor.chipSelectedText : YTColor.accent)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: opensTranscript ? .leading : .trailing)
            .background(isArmed ? YTColor.accent : YTColor.divider)
            .accessibilityHidden(true)
    }

    private func follow(_ distance: CGFloat) {
        isSwiping = true
        // Дальше порога карточка идёт туже: видно, что тянуть больше незачем.
        let extra = max(0, abs(distance) - Self.threshold)
        shift = (min(abs(distance), Self.threshold) + extra * 0.25) * (distance < 0 ? -1 : 1)
        let armed = abs(distance) >= Self.threshold
        if armed != isArmed {
            isArmed = armed
            if armed { AxrHaptics.shared.perform(.contentSelection) }
        }
    }

    private func finish(_ distance: CGFloat?) {
        if let distance, abs(distance) >= Self.threshold {
            if distance > 0 { showsTranscript = true } else { download() }
        }
        isArmed = false
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { shift = 0 }
        // Кнопка карточки получает отпускание пальца чуть позже жеста.
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            isSwiping = false
        }
    }

    private func download() {
        let service = SavedStreamService.shared
        guard !video.isLive else { service.notice = "Прямой эфир скачать нельзя"; return }
        service.downloadLightAudio(video) { result in
            if let message = result.message { service.notice = message }
        }
    }
}

private struct YTSwipeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.icon.font(.title2)
            configuration.title.font(.caption2.weight(.semibold))
        }
    }
}
#endif
