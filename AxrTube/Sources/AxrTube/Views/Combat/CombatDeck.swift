#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Экран боевого режима на месте видео: осциллограф, расход и кнопки в цветах темы.
/// Сеть не трогает: показывает накопленное счётчиком и звук из кэша.
struct CombatDeck: View {
    /// Высота к ширине. Картинки нет, поэтому экран выше обычных 9:16.
    static let portraitRatio: CGFloat = 1.02

    let vm: PlaybackViewModel
    /// Поверх раскрыта стенограмма: осциллографа не видно, рисовать его незачем.
    var isCovered = false
    let onLeave: () -> Void

    @Environment(SettingsStore.self) private var store

    var body: some View {
        GeometryReader { area in
            let isWide = area.size.width > area.size.height * 1.3
            VStack(spacing: 8) {
                header
                if isWide {
                    HStack(spacing: 16) {
                        scope
                        VStack(spacing: 10) { CombatReadouts(vm: vm) }.frame(width: area.size.width * 0.42)
                    }
                } else {
                    scope
                    CombatReadouts(vm: vm)
                }
                transport
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            // Ниже начинается зона касания полосы перемотки.
            .padding(.bottom, isWide ? 10 : YTScrubber.above - 4)
        }
        .foregroundStyle(YTColor.primaryText)
        // Поверх тех же мест встают обычные кнопки плеера.
        .allowsHitTesting(!vm.controlsVisible)
        .accessibilityHidden(vm.controlsVisible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.combat")
    }

    private var header: some View {
        HStack {
            Label("Боевой режим", systemImage: "bolt.shield.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(YTColor.accent)
                .allowsHitTesting(false)
            Spacer()
            Button {
                AxrHaptics.shared.perform(.contentSelection)
                store.settings.scopeStyle = store.settings.scopeStyle.next
            } label: {
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(YTColor.accent)
                    .frame(width: 44, height: 32)
                    .background(YTColor.chip, in: .capsule)
            }
            .buttonStyle(YTPressStyle())
            .accessibilityLabel("Вид осциллографа: \(store.settings.scopeStyle.displayName)")
            .accessibilityHint("Переключает на следующий")
            .accessibilityIdentifier("combat.scopeStyle")
            Button("Выключить", action: onLeave)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(YTColor.chip, in: .capsule)
                .buttonStyle(YTPressStyle())
                .accessibilityLabel("Выключить боевой режим")
                .accessibilityIdentifier("player.enableVideo")
        }
        .lineLimit(1)
    }

    private var scope: some View {
        CombatScope(videoID: vm.currentVideo?.id ?? "", time: vm.currentTime, duration: vm.duration,
                    isPlaying: vm.isPlaying, isCovered: isCovered, waiting: vm.isLoading ? vm.retryStatusMessage ?? "Подключение…" : nil)
            .allowsHitTesting(false)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            clock(formatDuration(vm.shownTime), .leading)
            SkipButton(vm: vm, forward: false, size: 30, revealsControls: false)
            Button {
                AxrHaptics.shared.perform(.playbackTransport)
                vm.togglePlayPause()
                vm.hideControls()
            } label: {
                Image(systemName: vm.videoEnded ? "arrow.counterclockwise" : (vm.isPlaying ? "pause.fill" : "play.fill"))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(YTColor.chipSelectedText)
                    .frame(width: 56, height: 56)
                    .background(YTColor.chipSelected, in: .circle)
            }
            .buttonStyle(YTPressStyle())
            .disabled(vm.isLoading)
            .opacity(vm.isLoading ? 0.35 : 1)
            .padding(.horizontal, 14)
            .accessibilityLabel(vm.videoEnded ? "Повторить" : (vm.isPlaying ? "Пауза" : "Воспроизвести"))
            .accessibilityIdentifier("combat.playPause")
            SkipButton(vm: vm, forward: true, size: 30, revealsControls: false)
            clock(vm.duration > 0 ? "−" + formatDuration(max(0, vm.duration - vm.shownTime)) : "", .trailing)
        }
    }

    private func clock(_ text: String, _ side: Alignment) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold).monospacedDigit())
            .foregroundStyle(YTColor.secondaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: side)
            .allowsHitTesting(false)
    }
}
#endif
