#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Свёрнутый ролик над вкладками. Касание или движение вверх открывает его, вниз — закрывает.
struct MiniPlayerView: View {
    let open: () -> Void
    @Environment(PlayerStateStore.self) private var player
    @Environment(PlayerRouter.self) private var router
    @State private var pull: CGFloat = 0

    private var vm: PlaybackViewModel { player.vm }

    var body: some View {
        let video = player.currentVideo
        VStack(spacing: 0) {
            YTThinProgress(vm: vm).frame(height: YTThinProgress.height)
            HStack(spacing: 0) {
                Button(action: open) {
                    HStack(spacing: 10) {
                        if vm.settings.combatMode {
                            Image(systemName: "bolt.shield.fill").font(.system(size: 22)).foregroundStyle(YTColor.accent)
                                .frame(height: 60).padding(.leading, 16)
                        } else {
                            picture(of: video).frame(width: 107, height: 60).background(.black).clipped()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                // Тот же знак, что на карточке этого ролика в ленте.
                                if !vm.settings.combatMode, !vm.videoEnded {
                                    NowPlayingBars(state: vm.isPlaying ? .playing : .paused, height: 14)
                                }
                                Text(video?.title ?? "").font(.system(size: 14, weight: vm.settings.combatMode ? .medium : .bold))
                            }
                            .foregroundStyle(vm.settings.combatMode ? YTColor.primaryText : YTColor.accent)
                            Text(video?.channelTitle ?? "").font(.system(size: 12)).foregroundStyle(YTColor.secondaryText)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                }
                .accessibilityLabel(video?.title ?? "Текущее видео")
                .accessibilityHint("Открыть видео")
                .accessibilityIdentifier("miniPlayer.open")
                if vm.settings.combatMode, vm.duration > 0 {
                    // Сколько осталось: главное число, когда картинки нет.
                    Text("−" + formatDuration(max(vm.duration - vm.shownTime, 0)))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(YTColor.accent)
                        .padding(.leading, 8)
                        .accessibilityLabel("Осталось \(formatDuration(max(vm.duration - vm.shownTime, 0)))")
                }
                transport
                button("Закрыть", "xmark", id: "close", action: close)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
        }
        // Стекло под ним общее с вкладками.
        .background(YTColor.elevated.opacity(0.35))
        .offset(y: max(0, pull))
        .opacity(1 - min(0.7, max(0, pull) / 120))
        .gesture(drag)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer")
    }

    @ViewBuilder private func picture(of video: Video?) -> some View {
        if vm.isAudioOnlyMode {
            ThumbnailFillView(primaryURL: video?.thumbnailURL, fallbackURLs: video?.thumbnailFallbackURLs ?? [])
                .overlay(alignment: .bottomLeading) {
                    Image(systemName: "headphones")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(.black.opacity(0.7), in: .rect(cornerRadius: 3))
                        .padding(3)
                }
        } else {
            PlayerPictureHost(picture: player.picture, isOwner: player.presentation == .miniPlayer)
        }
    }

    private var transport: some View {
        let (title, icon) = vm.videoEnded ? ("Повторить", "arrow.counterclockwise")
            : vm.isPlaying ? ("Пауза", "pause.fill") : ("Воспроизвести", "play.fill")
        return button(title, icon, id: "playPause") {
            AxrHaptics.shared.perform(.playbackTransport)
            vm.togglePlayPause()
        }
        .disabled(vm.player.currentItem == nil)
    }

    private func button(_ title: String, _ icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19)).foregroundStyle(YTColor.primaryText).frame(width: 48, height: 48)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("miniPlayer.\(id)")
    }

    private func close() {
        AxrHaptics.shared.perform(.primaryAction)
        router.closePlayback()
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { pull = $0.translation.height }
            .onEnded { end in
                if end.translation.height < -40 { open() } else if end.translation.height > 50 { close() }
                withAnimation(.easeOut(duration: 0.2)) { pull = 0 }
            }
    }
}
#endif
