#if os(iOS)
import SwiftUI
import AxrTubeCore

// MARK: - Панели поверх страницы ролика

extension PlayerView {
    /// Описание и комментарии в вертикальном положении живут под видео, см. `watchPage`.
    func panels(isFullScreen: Bool) -> some View {
        ZStack {
            switch panel {
            case .settings: settingsSheet
            case .quality: qualityPicker
            case .speed: speedPicker
            case .sleepTimer: sleepTimerPicker
            case .captions: captionPicker
            case .sound: soundPicker
            case .transcript: transcript
            case .description where isFullScreen: side { ytDescriptionPanel }
            case .comments where isFullScreen: side { YTCommentsSheet(videoID: currentVideo.id, onClose: closePanel) }
            case .upNext where isFullScreen: side { upNext }
            default: EmptyView()
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: panel)
    }

    func closePanel() { panel = nil }

    private func side(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.move(edge: .trailing))
    }

    private var transcript: some View {
        PlayerTranscriptPanel(
            captions: vm.captionsManager,
            videoTitle: currentVideo.title,
            onSeek: { vm.seek(to: $0) },
            onRetry: { Task { await vm.retryTranscript() } },
            onDismiss: closePanel
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: currentVideo.id) { await vm.loadCombatTranscriptIfNeeded() }
    }

    private var upNext: some View {
        YTUpNextPanel(currentID: currentVideo.id, related: vm.relatedVideos, onSelect: {
            closePanel()
            playerState.play(video: $0)
        }, onClose: closePanel)
    }

    // MARK: - Настройки

    private var settingsSheet: some View {
        let isCombat = store.settings.combatMode
        return PlayerSheet(close: closePanel) {
            toggle("Боевой режим", "bolt.shield.fill", Binding { store.settings.combatMode } set: { store.settings.combatMode = $0 })
                .tint(YTColor.accent)
            if !isCombat { row("slider.horizontal.3", "Качество", vm.qualityLabel ?? "Авто", opens: .quality) }
            if !vm.availableCaptions.isEmpty {
                row("captions.bubble", "Субтитры", vm.selectedCaption?.name ?? "Выкл.", opens: .captions)
            }
            row("speedometer", "Скорость воспроизведения", Self.name(ofSpeed: store.settings.playbackSpeed), opens: .speed)
            row("moon.zzz", "Таймер сна", Self.name(ofTimer: vm.sleepTimer.minutes), opens: .sleepTimer)
            if vm.availableAudioTracks.count > 1 {
                row("waveform", "Звуковая дорожка", vm.selectedAudioTrack?.name ?? "Авто", opens: .sound)
            }
            if !isCombat {
                toggle("Только звук (экономия трафика)", "headphones",
                       Binding { vm.requestedAudioOnlyMode } set: { vm.setVideoWanted(!$0) })
            }
            row("text.quote", "Текст видео", nil, opens: .transcript)
            PlayerSheetRow(icon: "chart.bar.xaxis", title: "Статистика для сисадминов",
                           value: vm.statsForNerdsVisible ? "Вкл." : nil) {
                closePanel()
                vm.toggleStatsForNerds()
            }
        }
        .accessibilityIdentifier("player.settings")
    }

    private func row(_ icon: String, _ title: String, _ value: String?, opens next: PlayerPanel) -> some View {
        PlayerSheetRow(icon: icon, title: title, value: value, opensMore: true) {
            AxrHaptics.shared.perform(.primaryAction)
            open(next)
        }
    }

    private func toggle(_ title: String, _ icon: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 18) {
                Image(systemName: icon).font(.system(size: 18)).frame(width: 24)
                Text(title).font(.system(size: 15))
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 50)
    }

    // MARK: - Выбор одного из списка

    private var qualityPicker: some View {
        PlayerSheet(title: "Качество", close: closePanel) {
            choice("Автоматически", isChosen: vm.selectedFormat == nil) { vm.chooseQuality(nil) }
            ForEach(vm.availableFormats) { format in
                choice(format.qualityLabel, note: format.codecShortLabel, isChosen: vm.selectedFormat?.id == format.id) {
                    vm.chooseQuality(format)
                }
            }
        }
    }

    private var speedPicker: some View {
        PlayerSheet(title: "Скорость воспроизведения", close: closePanel) {
            ForEach(AppSettings.availableSpeeds, id: \.self) { speed in
                choice(Self.name(ofSpeed: speed), isChosen: store.settings.playbackSpeed == speed) { vm.chooseSpeed(speed) }
            }
        }
    }

    private var sleepTimerPicker: some View {
        PlayerSheet(title: "Таймер сна", close: closePanel) {
            ForEach([nil] + SleepTimer.choices, id: \.self) { minutes in
                choice(Self.name(ofTimer: minutes), isChosen: vm.sleepTimer.minutes == minutes) { vm.setSleepTimer(minutes: minutes) }
            }
        }
    }

    private var captionPicker: some View {
        PlayerSheet(title: "Субтитры", close: closePanel) {
            choice("Выкл.", isChosen: vm.selectedCaption == nil) { vm.selectCaption(nil) }
            ForEach(vm.availableCaptions) { track in
                choice(track.name, note: track.isAutoGenerated ? "Создано автоматически" : nil,
                       isChosen: vm.selectedCaption?.id == track.id) { vm.selectCaption(track) }
            }
        }
    }

    private var soundPicker: some View {
        PlayerSheet(title: "Звуковая дорожка", close: closePanel) {
            choice("Автоматически", isChosen: vm.selectedAudioTrack == nil) { vm.selectAudioTrack(nil) }
            ForEach(vm.availableAudioTracks) { track in
                choice(track.name, note: track.isOriginal ? "Оригинал" : nil,
                       isChosen: vm.selectedAudioTrack?.id == track.id) { vm.selectAudioTrack(track) }
            }
        }
    }

    private func choice(_ title: String, note: String? = nil, isChosen: Bool, action: @escaping () -> Void) -> some View {
        PlayerSheetRow(icon: isChosen ? "checkmark" : nil, title: title, note: note.flatMap { $0.isEmpty ? nil : $0 }) {
            AxrHaptics.shared.perform(.settingsPicker)
            action()
            closePanel()
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private static func name(ofSpeed speed: Double) -> String { speed == 1 ? "Обычная" : "\(speed.formatted())×" }
    private static func name(ofTimer minutes: Int?) -> String { minutes.map { "\($0) мин" } ?? "Выкл." }
}
#endif
