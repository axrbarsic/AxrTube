#if os(iOS)
import SwiftUI
import AxrTubeCore

/// YouTube iOS player chrome: minimize, autoplay, cast, captions and settings
/// on top; previous / play-pause / next in the centre; time, scrubber and
/// full-screen at the bottom.
struct YTPlayerControls: View {
    let isLandscape: Bool
    let safeAreaInsets: EdgeInsets
    let isFullScreen: Bool
    let onToggleFullScreen: () -> Void
    let onMinimize: () -> Void
    let isPiPAvailable: Bool
    let isPiPActive: Bool
    let onTogglePiP: () -> Void
    let onSettings: () -> Void
    let onCaptions: () -> Void
    /// Без видео под кнопками лежат крупные цифры: их надо затемнить сильнее.
    var dimming = 0.45
    var landscapeActions: LandscapeActions? = nil

    /// Buttons YouTube shows along the bottom of the full-screen player.
    struct LandscapeActions {
        var likeStatus: LikeStatus
        var likeCount: String?
        var like: () -> Void
        var dislike: () -> Void
        var comments: () -> Void
        var share: () -> Void
        var upNext: () -> Void
    }

    @Environment(PlayerStateStore.self) private var playerState
    @Environment(SettingsStore.self) private var store
    private var vm: PlaybackViewModel { playerState.vm }

    var body: some View {
        ZStack {
            Color.black.opacity(dimming)
                .contentShape(Rectangle())
                .onTapGesture { vm.toggleControls() }
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                centre
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(.top, isLandscape ? max(safeAreaInsets.top, 12) : 4)
            .padding(.bottom, isLandscape ? max(safeAreaInsets.bottom, 10) : 0)
            .padding(.horizontal, isLandscape ? max(max(safeAreaInsets.leading, safeAreaInsets.trailing), 12) : 4)
        }
        .foregroundStyle(.white)
    }

    // MARK: Top

    private var topBar: some View {
        HStack(spacing: 2) {
            iconButton("chevron.down", label: isFullScreen ? "Выйти из полноэкранного режима" : "Свернуть", size: 22, action: onMinimize)
                .accessibilityIdentifier("player.backButton")
            if isLandscape {
                Text(vm.playerInfo?.video.title ?? playerState.currentVideo?.title ?? "")
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityIdentifier("player.titleLabel")
            }
            Spacer()
            autoplayToggle
            AirPlayButton()
                .frame(width: 40, height: 40)
                .accessibilityIdentifier("player.airPlayButton")
            if isPiPAvailable {
                iconButton(isPiPActive ? "pip.exit" : "pip.enter",
                           label: isPiPActive ? "Закрыть картинку в картинке" : "Картинка в картинке",
                           size: 18, action: onTogglePiP)
                    .accessibilityIdentifier("player.pipButton")
            }
            iconButton(vm.selectedCaption == nil ? "captions.bubble" : "captions.bubble.fill", label: "Субтитры", size: 19, action: onCaptions)
                .disabled(vm.availableCaptions.isEmpty)
                .opacity(vm.availableCaptions.isEmpty ? 0.4 : 1)
            iconButton("gearshape", label: "Настройки", size: 20, action: onSettings)
                .accessibilityIdentifier("player.moreButton")
        }
    }

    private var autoplayToggle: some View {
        @Bindable var store = store
        return Button {
            AxrHaptics.shared.perform(.settingsToggle)
            store.settings.autoplayEnabled.toggle()
            vm.toastMessage = store.settings.autoplayEnabled ? "Автовоспроизведение включено" : "Автовоспроизведение выключено"
        } label: {
            ZStack(alignment: store.settings.autoplayEnabled ? .trailing : .leading) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 34, height: 14)
                Circle()
                    .fill(store.settings.autoplayEnabled ? .white : Color(white: 0.75))
                    .frame(width: 20, height: 20)
                    .overlay {
                        Image(systemName: store.settings.autoplayEnabled ? "play.fill" : "pause.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.black)
                    }
            }
            .frame(width: 44, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.settings.autoplayEnabled ? "Автовоспроизведение включено" : "Автовоспроизведение выключено")
    }

    // MARK: Centre

    private var centre: some View {
        HStack(spacing: isLandscape ? 40 : 18) {
            iconButton("backward.end.fill", label: "Предыдущее видео", size: 24) { vm.playPrevious() }
                .disabled(!vm.hasPrevious || vm.isLoading)
                .opacity(vm.hasPrevious && !vm.isLoading ? 1 : 0.35)
                .accessibilityIdentifier("player.prevBtn")
            SkipButton(vm: vm, forward: false)
            Button {
                AxrHaptics.shared.perform(.playbackTransport)
                vm.togglePlayPause()
            } label: {
                Image(systemName: vm.videoEnded ? "arrow.counterclockwise" : (vm.isPlaying ? "pause.fill" : "play.fill"))
                    .font(.system(size: 34))
                    .frame(width: 64, height: 64)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(vm.isLoading)
            .opacity(vm.isLoading ? 0 : 1)
            .accessibilityLabel(vm.videoEnded ? "Повторить" : (vm.isPlaying ? "Пауза" : "Воспроизвести"))
            .accessibilityIdentifier("player.playPauseButton")
            SkipButton(vm: vm, forward: true)
            iconButton("forward.end.fill", label: "Следующее видео", size: 24) { vm.playNext() }
                .disabled(!vm.hasNext)
                .opacity(vm.hasNext ? 1 : 0.35)
                .accessibilityIdentifier("player.nextBtn")
        }
    }

    // MARK: Bottom

    private var bottomBar: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                (Text(formatDuration(vm.shownTime))
                    + Text(" / ").foregroundColor(.white.opacity(0.7))
                    + Text(formatDuration(vm.duration)).foregroundColor(.white.opacity(0.7)))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .accessibilityIdentifier("player.currentTimeLabel")
                if vm.isFullyCached {
                    Label("В кэше", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(YTProgressLayers.cacheColor)
                        .accessibilityIdentifier("player.fullyCachedBadge")
                }
                if let chapter = vm.currentChapter {
                    Text("• \(chapter.title)")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                Spacer()
                iconButton(isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                           label: isFullScreen ? "Выйти из полноэкранного режима" : "Во весь экран", size: 17,
                           action: onToggleFullScreen)
                .accessibilityIdentifier("player.landscapeLockButton")
            }
            .padding(.leading, 10)
            if isLandscape {
                YTScrubber(vm: vm, placement: .inline).padding(.horizontal, 6)
            } else {
                // Вертикально полоса лежит на краю видео и видна всегда, даже без кнопок.
                Color.clear.frame(height: YTScrubber.above).allowsHitTesting(false)
            }
            if isLandscape, let actions = landscapeActions {
                landscapeRow(actions)
            }
        }
    }

    private func landscapeRow(_ actions: LandscapeActions) -> some View {
        HStack(spacing: 8) {
            pill(actions.likeStatus == .like ? "hand.thumbsup.fill" : "hand.thumbsup", actions.likeCount ?? "Нравится", action: actions.like)
            pill(actions.likeStatus == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown", nil, action: actions.dislike)
            pill("text.bubble", "Комментарии", action: actions.comments)
            pill("arrowshape.turn.up.right", "Поделиться", action: actions.share)
            Spacer()
            pill("rectangle.stack", "Далее", action: actions.upNext)
        }
        .padding(.top, 6)
    }

    private func pill(_ icon: String, _ title: String?, action: @escaping () -> Void) -> some View {
        Button {
            AxrHaptics.shared.perform(.primaryAction)
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14))
                if let title { Text(title).font(.system(size: 13, weight: .medium)) }
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(.white.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ symbol: String, label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            AxrHaptics.shared.perform(.primaryAction)
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
#endif
