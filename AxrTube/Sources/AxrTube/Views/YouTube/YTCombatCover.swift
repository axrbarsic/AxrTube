#if os(iOS)
import SwiftUI

/// Обложка во всю карточку боевого режима. Слева она уходит в фон темы, чтобы текст читался,
/// справа проступает; в «Матрице» — в тех же зелёных тонах, что и обычные обложки.
struct YTCombatCover: View {
    let urls: [URL]

    var body: some View {
        GeometryReader { area in
            CachedRemoteImage(urls: urls) { image in
                Image(uiImage: image)
                    .resizable()
                    .axrVideoPreviewAppearance()
                    .scaledToFill()
                    .frame(width: area.size.width, height: area.size.height)
                    .clipped()
                    .overlay { veil }
                    .transition(.opacity)
            } placeholder: {
                Color.clear
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var veil: some View {
        let shade = YTColor.background
        return ZStack {
            LinearGradient(stops: [.init(color: shade.opacity(0.86), location: 0), .init(color: shade.opacity(0.68), location: 0.45),
                                   .init(color: shade.opacity(0.34), location: 1)], startPoint: .leading, endPoint: .trailing)
            // Под длительностью темнее: она стоит на самой яркой части картинки.
            LinearGradient(colors: [.clear, shade.opacity(0.62)], startPoint: UnitPoint(x: 0.5, y: 0.3), endPoint: .bottom)
            if YTTheme.isMatrix {
                LinearGradient(colors: [YTColor.accent.opacity(0.05), YTColor.accent.opacity(0.2)], startPoint: .leading, endPoint: .trailing)
            }
        }
    }
}
#endif
