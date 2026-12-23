#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Подпись на карточке: сколько скачано, а у готового слово «Офлайн» и размер.
struct SavedOnPhoneBadge: View {
    let state: SavedOnPhone

    private var isReady: Bool { if case .ready = state { true } else { false } }
    private var isWaiting: Bool { state == .loading(0) }

    var body: some View {
        Label(state.label, systemImage: isReady ? "checkmark.circle.fill" : isWaiting ? "clock" : "arrow.down.circle")
            .labelIconToTitleSpacing(3)
            .fontWeight(isWaiting ? .regular : .bold)
            .monospacedDigit()
            .foregroundStyle(isWaiting ? YTColor.secondaryText : YTColor.cached)
            .fixedSize()
    }
}

/// Полоса скачивания во всю ширину карточки. Пока ролик качается, она мягко мигает.
struct SavedOnPhoneBar: View {
    let part: Double
    static let height: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBright = false

    var body: some View {
        GeometryReader { geo in
            Rectangle().fill(YTColor.cached)
                .opacity(isBright || reduceMotion ? 1 : 0.55)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: isBright)
                .frame(width: geo.size.width * max(part, 0.06))
                .animation(.easeOut(duration: 0.6), value: part)
        }
        .frame(height: Self.height)
        .background(YTColor.track)
        .onAppear { isBright = true }
        .accessibilityHidden(true)
    }
}

/// Тонкое окаймление скачанного ролика. Фон карточки не меняется: цветная подложка спорит с темой.
struct SavedOnPhoneFrame: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(YTColor.cached, lineWidth: 1.5)
            .padding(.horizontal, 8)
            .padding(.top, 4)
            // Снизу проходит полоса просмотра, рамка её не касается.
            .padding(.bottom, 8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
