#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Карточка боевого режима: только текст, без обложки и аватара.
/// Полоса просмотра идёт от края до края экрана и заодно отделяет ролики друг от друга.
/// Высота у всех одинаковая: место под каждую строку занято, даже если YouTube её не прислал.
struct YTCombatCard<Menu: View>: View {
    let title: String
    let channel: String
    /// Просмотры и дата.
    let details: String
    /// Длительность; у трансляции её нет.
    let length: String
    let isLive: Bool
    let watched: WatchedProgress?
    /// Скачан или качается; `nil`, если ролик не скачивали.
    var saved: SavedOnPhone?
    /// Появился в подписках с прошлого захода.
    var isNew = false
    /// Ролик сейчас в плеере.
    var nowPlaying: NowPlaying?
    var player: PlayerStateStore?
    @ViewBuilder let menu: Menu

    private var isFinished: Bool { watched?.isFinished == true }
    private var isOffline: Bool { if case .ready = saved { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(nowPlaying != nil ? YTColor.accent : isFinished ? YTColor.secondaryText : YTColor.primaryText)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Кнопка выше строки текста: под коротким названием она оставляла бы пустоту.
                menu.padding(.vertical, -6)
            }
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    // Нет просмотров и даты — канал опускается на нижнюю строку, высота та же.
                    if details.isEmpty { Text(verbatim: " ") }
                    HStack(spacing: 8) {
                        Text(channel.isEmpty ? " " : channel)
                        if let saved { SavedOnPhoneBadge(state: saved) }
                    }
                    if !details.isEmpty { Text(details) }
                }
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 0) {
                    if let nowPlaying {
                        NowPlayingLabel(state: nowPlaying).foregroundStyle(YTColor.accent)
                    } else if isNew, watched == nil {
                        NewVideoMark.text
                    } else {
                        Text(watched?.shortLabel ?? " ").monospacedDigit()
                    }
                    time
                }
                .fixedSize()
                .padding(.trailing, 6)
            }
            .font(.footnote)
            .foregroundStyle(YTColor.secondaryText)
            .lineLimit(1)
        }
        .multilineTextAlignment(.leading)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                if case .loading(let part) = saved, part > 0 { SavedOnPhoneBar(part: part) }
                if nowPlaying != nil, let player {
                    NowPlayingBar(player: player, track: YTColor.track, height: 5)
                } else if let watched {
                    YTWatchedBar(fraction: watched.fraction, track: YTColor.track, height: 5)
                } else {
                    Rectangle().fill(YTColor.divider).frame(height: 1)
                }
            }
        }
        .overlay { if isOffline { SavedOnPhoneFrame() } }
        .nowPlayingBackground(nowPlaying)
        .contentShape(Rectangle())
    }

    private var time: some View {
        Text(isLive ? "ЭФИР" : length.isEmpty ? " " : length)
            .font(.system(.title2, design: .rounded, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(isFinished && nowPlaying == nil ? YTColor.secondaryText : YTColor.accent)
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
