#if os(iOS)
import SwiftUI
import AxrTubeCore

extension View {
    /// Красная полоска просмотренного по нижнему краю обложки. Везде одна и та же.
    func watchedMark(_ videoID: String?) -> some View {
        overlay(alignment: .bottom) { if let videoID { WatchedMark(videoID: videoID) } }
    }
}

private struct WatchedMark: View {
    let videoID: String
    @Environment(PlayerStateStore.self) private var player: PlayerStateStore?

    var body: some View {
        if let player, player.currentVideo?.id == videoID, !player.vm.videoEnded {
            NowPlayingBar(player: player)
        } else if let watched = WatchedLibrary.shared.progress(videoID) {
            YTWatchedBar(fraction: watched.fraction)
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
