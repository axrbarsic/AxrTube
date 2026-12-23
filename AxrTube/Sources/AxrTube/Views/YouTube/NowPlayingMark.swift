#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Состояние карточки, чей ролик сейчас в плеере.
enum NowPlaying: Equatable {
    case playing, paused

    @MainActor
    init?(_ video: Video, in player: PlayerStateStore?) {
        guard let player, player.currentVideo?.id == video.id, !player.vm.videoEnded else { return nil }
        self = player.vm.isPlaying ? .playing : .paused
    }

    var label: String { self == .playing ? "Играет" : "Пауза" }
}

/// Живые волны и слово «Играет»; на паузе волны замирают.
struct NowPlayingLabel: View {
    let state: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label(state.label, systemImage: state == .playing ? "waveform" : "pause.fill")
            .labelIconToTitleSpacing(4)
            .fontWeight(.bold)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: state == .playing && !reduceMotion)
    }
}

/// Полоса просмотра играющего ролика: движется вместе со звуком.
/// Часы плеера читает только она, остальная карточка от них не перерисовывается.
struct NowPlayingBar: View {
    let player: PlayerStateStore
    var track = Color.white.opacity(0.35)
    var height: CGFloat = 3

    var body: some View {
        let vm = player.vm
        YTWatchedBar(fraction: vm.duration > 0 ? max(vm.currentTime / vm.duration, 0) : 0, track: track, height: height)
    }
}

extension View {
    /// Подсвеченный фон и яркая черта слева у играющего ролика.
    func nowPlayingBackground(_ state: NowPlaying?) -> some View {
        background {
            if state != nil {
                YTColor.accent.opacity(0.16)
                    .overlay(alignment: .leading) { YTColor.accent.frame(width: 5) }
            }
        }
        .accessibilityValue(state.map { $0 == .playing ? "Сейчас играет" : "На паузе" } ?? "")
    }
}
#endif
