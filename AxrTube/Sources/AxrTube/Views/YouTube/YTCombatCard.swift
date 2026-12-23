#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Карточка боевого режима: только текст, без обложки и аватара.
/// Полоса просмотра идёт от края до края экрана и заодно отделяет ролики друг от друга.
struct YTCombatCard<Menu: View>: View {
    let title: String
    let channel: String
    /// Просмотры и дата.
    let details: String
    /// Длительность; у трансляции её нет.
    let length: String
    let isLive: Bool
    let watched: WatchedProgress?
    @ViewBuilder let menu: Menu

    private var isFinished: Bool { watched?.isFinished == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isFinished ? YTColor.secondaryText : YTColor.primaryText)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Кнопка выше строки текста: под коротким названием она оставляла бы пустоту.
                menu.padding(.vertical, -6)
            }
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if !channel.isEmpty { Text(channel) }
                    if !details.isEmpty { Text(details) }
                    if let watched { Text(watched.label).monospacedDigit() }
                }
                .font(.footnote)
                .foregroundStyle(YTColor.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                time.padding(.trailing, 6)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
            if let watched {
                YTWatchedBar(fraction: watched.fraction, track: YTColor.track, height: 5)
            } else {
                Rectangle().fill(YTColor.track).frame(height: 1)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var time: some View {
        if isLive || !length.isEmpty {
            Text(isLive ? "ЭФИР" : length)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(isFinished ? YTColor.secondaryText : YTColor.accent)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// Полоска просмотренного: на обложках тонкая, в боевом режиме во всю ширину экрана.
struct YTWatchedBar: View {
    let fraction: Double
    var track = Color.white.opacity(0.35)
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(track)
                Rectangle().fill(YTColor.played).frame(width: geo.size.width * min(fraction, 1))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
#endif
