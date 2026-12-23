#if os(iOS)
import SwiftUI
import AxrTubeCore

// MARK: - Видео и всё, что поверх него

extension PlayerView {
    func stage(isFullScreen: Bool) -> some View {
        let isCombat = showsCombatDeck
        return GeometryReader { area in
            ZStack {
                Color.black
                PlayerPictureHost(picture: playerState.picture, fills: store.settings.videoGravityMode == .fill,
                                  isOwner: playerState.presentation == .fullScreen)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                if vm.isAudioOnlyMode { AudioOnlyCover(vm: vm, isCombat: isCombat) }
                PlayerGestures(isEnabled: !vm.isScrubbing && !vm.controlsVisible) { handle($0, isFullScreen: isFullScreen) }
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                if isCombat { CombatDeck(vm: vm, isCovered: showsSpokenStage, onLeave: leaveCombat) }
                if vm.isLoading, !isCombat { LoadingNote(text: vm.retryStatusMessage).transition(.opacity) }
                if vm.isHoldingToSpeed { HoldSpeedBadge().transition(.opacity.combined(with: .scale(scale: 0.85))) }
                if vm.controlsVisible { controls(in: area, isFullScreen: isFullScreen).transition(.opacity) }
                if let error = vm.error { PlaybackErrorNote(error: error) { vm.retryLoad() } }
                sponsorOffer
                captionLine
                EndCardsLayer(cards: vm.endCards.filter { $0.isVisible(at: vm.currentTime) }) { vm.load(video: $0) }
                if vm.statsForNerdsVisible { PlaybackStatsView(rows: vm.stats).transition(.opacity) }
            }
            .animation(.easeInOut(duration: 0.2), value: vm.controlsVisible)
            .animation(.easeInOut(duration: 0.2), value: vm.isLoading)
            .animation(.easeOut(duration: 0.15), value: vm.isHoldingToSpeed)
            .animation(.easeInOut(duration: 0.2), value: vm.statsForNerdsVisible)
        }
        .background((isCombat ? YTColor.background : .black).ignoresSafeArea())
        .toast(message: $seekHint)
        .toast(message: Binding { vm.toastMessage } set: { vm.toastMessage = $0 })
    }

    /// Панель вместо картинки, пока боевой режим не качает видео.
    var showsCombatDeck: Bool { vm.isAudioOnlyMode && !vm.settings.policy.allowsVideo }

    private func handle(_ gesture: PlayerGesture, isFullScreen: Bool) {
        switch gesture {
        case .tap:
            // Касание во время заставок предназначено им.
            guard !vm.hasVisibleEndCards else { return }
            AxrHaptics.shared.perform(.primaryAction)
            vm.toggleControls()
        case .seek(let forward, let total):
            AxrHaptics.shared.perform(.seekCommit)
            vm.seekRelative(seconds: Double(forward ? TapSeek.step : -TapSeek.step))
            // Иначе появившиеся кнопки перехватят следующее касание.
            vm.hideControls()
            seekHint = forward ? "\(total) с »" : "« \(-total) с"
        case .holdBegan: vm.beginHoldSpeed()
        case .holdEnded: vm.endHoldSpeed()
        case .dragged(let distance):
            if !isFullScreen, !reduceMotion { dragOffset = max(distance, 0) }
        case .dragCancelled:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { dragOffset = 0 }
        case .swipeDown: close(isFullScreen: isFullScreen)
        case .swipeUp:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { dragOffset = 0 }
            if !isFullScreen { setFullScreen(true) }
        }
    }

    private func controls(in area: GeometryProxy, isFullScreen: Bool) -> some View {
        // Внизу полоса перемотки: движение по ней не сворачивает плеер.
        let scrubberHeight = isFullScreen ? 114 : YTScrubber.above + 40
        return YTPlayerControls(
            isLandscape: isFullScreen,
            safeAreaInsets: area.safeAreaInsets,
            isFullScreen: isFullScreen,
            onToggleFullScreen: { setFullScreen(!isFullScreen) },
            onMinimize: { close(isFullScreen: isFullScreen) },
            isPiPAvailable: pictureInPicture.isAvailable,
            isPiPActive: pictureInPicture.isActive,
            onTogglePiP: { pictureInPicture.toggle() },
            onSettings: { open(.settings) },
            onCaptions: { open(.captions) },
            dimming: showsCombatDeck ? 0.82 : 0.45,
            landscapeActions: .init(
                likeStatus: vm.rating.status,
                likeCount: owner.info.likeCountText,
                like: { vm.rate(.like) },
                dislike: { vm.rate(.dislike) },
                comments: { vm.hideControls(); open(.comments) },
                share: share,
                upNext: { vm.hideControls(); open(.upNext) }
            )
        )
        .ignoresSafeArea()
        .simultaneousGesture(DragGesture(minimumDistance: 50).onEnded { drag in
            guard !vm.isScrubbing, drag.startLocation.y < area.size.height - scrubberHeight,
                  abs(drag.translation.height) > max(50, abs(drag.translation.width)) else { return }
            handle(drag.translation.height > 0 ? .swipeDown : .swipeUp, isFullScreen: isFullScreen)
        })
    }

    @ViewBuilder private var sponsorOffer: some View {
        if let offer = vm.sponsors.offer {
            Button("Пропустить: \(offer.category.title.lowercased())") {
                AxrHaptics.shared.perform(.playbackTransport)
                vm.sponsors.acceptOffer()
            }
            .buttonStyle(.borderedProminent)
            .tint(offer.category.color)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .accessibilityIdentifier("player.skipSegment")
        }
    }

    @ViewBuilder private var captionLine: some View {
        if vm.selectedCaption != nil, let cue = vm.captionsManager.currentCaptionCue {
            Text(cue.text)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.vertical, 5)
                .padding(.horizontal, 10)
                .background(.black.opacity(0.78), in: .rect(cornerRadius: 5))
                .padding(.horizontal, 24)
                // Над полосой перемотки, когда она видна.
                .padding(.bottom, vm.controlsVisible ? 130 : 24)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityIdentifier("player.caption")
        }
    }

    // MARK: - Общие действия

    func open(_ next: PlayerPanel) { panel = next }

    /// На время выбора получателя ролик встаёт на паузу.
    func share() {
        guard let link = URL(string: "https://www.youtube.com/watch?v=\(currentVideo.id)") else { return }
        let wasPlaying = vm.isPlaying
        if wasPlaying { vm.route.userPause(reason: "share sheet") }
        ShareSheet.present(link) { [vm] in
            if wasPlaying { vm.route.userPlay(reason: "share sheet closed") }
        }
    }

    func openChannel() {
        guard let channel = owner.info.channelId ?? currentVideo.channelId, !channel.isEmpty else { return }
        NotificationCenter.default.post(name: .openChannel, object: nil, userInfo: ["channelId": channel])
        playerState.minimize()
    }
}
#endif
