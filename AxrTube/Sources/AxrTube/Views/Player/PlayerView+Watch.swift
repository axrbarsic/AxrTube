#if os(iOS)
import SwiftUI
import AxrTubeCore

// MARK: - YouTube watch page layout
//
// Portrait: 16:9 player on top, details and related videos below; comments
// slide over the details area while the video keeps playing above.
// Landscape (device rotated): the player alone fills the screen.
extension PlayerView {

    var watchPage: some View {
        GeometryReader { geo in
            let isFullScreen = geo.size.width > geo.size.height
            VStack(spacing: 0) {
                // Keep the representable and its AVPlayerLayer mounted during
                // rotation; only the viewport size and chrome should change.
                stage(isFullScreen: isFullScreen)
                    .frame(height: isFullScreen ? geo.size.height : (geo.size.width * (showsCombatDeck ? CombatDeck.portraitRatio : 9 / 16)).rounded())
                    .clipped()
                    .overlay(alignment: .bottom) {
                        if !isFullScreen && !showsCombatDeck && vm.isAudioOnlyMode && vm.requestedAudioOnlyMode && !vm.controlsVisible && currentVideo.localMediaKind != .audio {
                            Button {
                                if store.settings.combatMode { store.settings.combatMode = false }
                                else { vm.setVideoWanted(true) }
                            } label: {
                                Label(store.settings.combatMode ? "Боевой режим · Выключить" : "Только звук · Включить видео", systemImage: store.settings.combatMode ? "bolt.shield.fill" : "headphones")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(height: 32)
                                    .padding(.horizontal, 12)
                                    .background(.black.opacity(0.7), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, YTScrubber.above)
                            .accessibilityIdentifier("player.enableVideo")
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if !isFullScreen {
                            YTScrubber(vm: vm, placement: .edge, track: showsCombatDeck ? YTColor.divider : .white.opacity(0.4))
                                .offset(y: YTScrubber.below)
                        }
                    }
                    // Зона касания полосы заходит на подробности под видео.
                    .zIndex(1)
                if !isFullScreen {
                    ZStack {
                        watchDetails
                        if panel == .description {
                            ytDescriptionPanel
                                .transition(.move(edge: .bottom))
                        }
                        if panel == .comments {
                            YTCommentsSheet(videoID: currentVideo.id, onClose: closePanel)
                                .transition(.move(edge: .bottom))
                        }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: panel)
                }
            }
            .background(YTColor.background)
            .scaleEffect(1 - min(dragOffset / 1600, 0.15), anchor: .top)
            .offset(y: dragOffset)
            .opacity(1 - min(dragOffset / 900, 0.35))
            .overlay { panels(isFullScreen: isFullScreen) }
        }
        .overlay { spokenStage }
        .background((showsCombatDeck ? YTColor.background : .black).ignoresSafeArea(edges: .top))
        .task(id: WatchOwnerRequest(videoID: currentVideo.id, auth: authService.authSnapshot, isCombat: store.settings.combatMode)) {
            let snapshot = authService.authSnapshot
            await owner.load(video: currentVideo, api: vm.api, auth: snapshot, allowsNetwork: !store.settings.combatMode)
        }
    }

    /// Стенограмма на весь экран. Лежит поверх страницы, а не отдельным экраном: уход страницы остановил бы звук.
    @ViewBuilder private var spokenStage: some View {
        if showsSpokenStage, showsCombatDeck, store.settings.spokenTranscript {
            SpokenTranscriptView(vm: vm, place: .stage) { setSpokenStage(false) }
                .background(YTColor.background.ignoresSafeArea())
                .persistentSystemOverlays(.hidden)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))
        }
    }

    private func setSpokenStage(_ isShown: Bool) {
        withAnimation(.spring(duration: 0.4, bounce: 0.18)) { showsSpokenStage = isShown }
    }

    func leaveCombat() { store.settings.combatMode = false }

    /// Show readiness only after the pinned library verifies this rendition.
    /// A filled playback cache is not itself an offline save.
    func ytSaveState(for video: Video) -> YTWatchDetails.SaveState {
        guard let saved = PinnedStreamLibrary.shared.entry(video.id), !saved.isFromNews else { return .none }
        return saved.isComplete ? .saved : .saving(saved.progress)
    }

    private func saveFromWatch(_ video: Video, audioOnly: Bool) {
        SavedStreamService.shared.save(video, audioOnly: audioOnly) { result in
            guard currentVideo.id == video.id, let message = result.message else { return }
            vm.toastMessage = message
        }
    }

    private struct WatchOwnerRequest: Equatable {
        let videoID: String
        let auth: AuthSessionSnapshot
        var isCombat = false
    }

    private var watchDetails: some View {
        let current = currentVideo
        let signedIn = authService.isSignedIn
        return YTWatchDetails(
            video: current,
            related: vm.relatedVideos,
            likeStatus: vm.rating.status,
            owner: owner.info,
            isSubscribed: owner.subscription.isSubscribed,
            isSignedIn: signedIn,
            saveState: ytSaveState(for: current),
            actions: .init(
                like: {
                    AxrHaptics.shared.perform(.primaryAction)
                    vm.rate(.like)
                },
                dislike: {
                    AxrHaptics.shared.perform(.primaryAction)
                    vm.rate(.dislike)
                },
                share: share,
                downloadVideo: {
                    saveFromWatch(current, audioOnly: vm.isAudioOnlyMode)
                },
                downloadAudio: {
                    saveFromWatch(current, audioOnly: true)
                },
                removeSaved: {
                    SavedStreamService.shared.remove(current.id)
                    vm.toastMessage = "Удалено из сохранённого"
                },
                saveToWatchLater: {
                    Task { await vm.addToWatchLater(current) }
                },
                transcript: { open(.transcript) },
                description: { open(.description) },
                comments: { open(.comments) },
                channel: openChannel,
                subscribe: {
                    AxrHaptics.shared.perform(.primaryAction)
                    let api = vm.api, auth = authService.authSnapshot
                    Task {
                        if let message = await owner.toggleSubscription(video: current, api: api, auth: auth) {
                            vm.toastMessage = message
                        }
                    }
                },
                selectRelated: { next in
                    AxrHaptics.shared.perform(.contentSelection)
                    playerState.play(video: next)
                }
            ),
            spoken: showsCombatDeck && store.settings.spokenTranscript
                ? SpokenTranscriptView(vm: vm, isCovered: showsSpokenStage) { setSpokenStage(true) } : nil
        )
        .id(current.id)
    }
}
#endif
