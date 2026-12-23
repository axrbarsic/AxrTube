#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Карточка боевого режима: только текст, без обложки и аватара.
struct YTCombatCard<Badge: View, Menu: View>: View {
    let title: String
    let meta: String
    let watched: WatchedProgress?
    @ViewBuilder let badge: Badge
    @ViewBuilder let menu: Menu

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "headphones").foregroundStyle(YTColor.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(3)
                Text(meta).font(.caption).foregroundStyle(YTColor.secondaryText)
                if let watched {
                    Text(watched.label).font(.caption2).monospacedDigit().foregroundStyle(YTColor.secondaryText)
                    YTWatchedBar(fraction: watched.fraction).clipShape(Capsule())
                }
            }
            Spacer(minLength: 0)
            badge
            menu
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .contentShape(Rectangle())
    }
}

/// Красная полоска просмотренного, как на обложках YouTube.
struct YTWatchedBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.35))
                Rectangle().fill(YTColor.brandRed).frame(width: geo.size.width * min(fraction, 1))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}
#endif
