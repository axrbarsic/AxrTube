#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Подпись на карточке: сколько скачано, а у готового — залитая метка «Офлайн».
struct SavedOnPhoneBadge: View {
    let state: SavedOnPhone

    private var isReady: Bool { if case .ready = state { true } else { false } }

    var body: some View {
        Label(state.label, systemImage: isReady ? "checkmark.circle.fill" : "arrow.down.circle")
            .labelIconToTitleSpacing(3)
            .fontWeight(.bold)
            .monospacedDigit()
            .foregroundStyle(isReady ? Color.black : YTColor.cached)
            .padding(.horizontal, isReady ? 7 : 0)
            .padding(.vertical, 1)
            .background(isReady ? YTColor.cached : .clear, in: .capsule)
            // Метка не должна менять высоту строки: все карточки одинаковые.
            .padding(.vertical, -1)
            .fixedSize()
    }
}

/// Полоса скачивания во всю ширину карточки. Пока ролик готовится, мигает её начало.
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

/// Фон карточки: пока ролик качается, синева заливает её слева направо, у готового закрывает целиком.
struct SavedOnPhoneBackground: View {
    let state: SavedOnPhone?

    private var part: Double {
        switch state {
        case nil: 0
        case .loading(let part): part
        case .ready: 1
        }
    }

    var body: some View {
        GeometryReader { geo in
            YTColor.cached.opacity(0.17)
                .frame(width: geo.size.width * part)
                .animation(.easeOut(duration: 0.6), value: part)
        }
        .accessibilityHidden(true)
    }
}
#endif
