#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Полоса перемотки: просмотренное, скачанное, вставки спонсоров и главы.
/// Палец ловит вся зона высотой 44 точки, сама полоса внутри неё тоньше.
struct YTScrubber: View {
    enum Placement {
        /// На нижнем краю видео.
        case edge
        /// Между другими кнопками, по центру зоны касания.
        case inline
    }

    /// Зона касания над краем видео и под ним.
    static let above: CGFloat = 34
    static let below: CGFloat = 10
    private static let hitHeight = above + below

    let vm: PlaybackViewModel
    let placement: Placement
    var track: Color = .white.opacity(0.4)

    @Environment(SettingsStore.self) private var settingsStore
    @GestureState private var isDragging = false
    @State private var grip: ScrubGrip?

    private var thickness: CGFloat { vm.isScrubbing ? 16 : (placement == .inline || vm.controlsVisible ? 10 : 8) }
    private var knobSize: CGFloat { vm.isScrubbing ? 30 : (placement == .inline || vm.controlsVisible ? 20 : 0) }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let x = width * CGFloat(min(max(vm.shownTime / max(vm.duration, 1), 0), 1))
            let bottom = placement == .edge ? Self.above : (Self.hitHeight + thickness) / 2
            bar(width: width, x: x)
                .offset(y: bottom - thickness)
                .overlay(alignment: .topLeading) {
                    if vm.isScrubbing { bubble(at: x, width: width).offset(y: bottom - thickness - 62) }
                }
                .frame(width: width, height: Self.hitHeight, alignment: .topLeading)
                .contentShape(.rect)
                .highPriorityGesture(drag(width: width, knob: x))
        }
        .frame(height: Self.hitHeight)
        .allowsHitTesting(vm.duration > 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: vm.isScrubbing)
        .animation(.easeOut(duration: 0.15), value: vm.controlsVisible)
        .onChange(of: isDragging) { _, dragging in
            guard !dragging else { return }
            // Состояние жеста сбрасывается и после обычного завершения, и когда его отобрала система.
            // Обычное к этому времени уже перемотало ролик.
            Task { @MainActor in
                guard !isDragging else { return }
                grip = nil
                vm.cancelScrub()
            }
        }
        .onDisappear { vm.cancelScrub() }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("player.progressBar")
        .accessibilityLabel("Перемотка")
        .accessibilityValue("\(formatDuration(vm.shownTime)) из \(formatDuration(vm.duration))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: vm.seekRelative(seconds: Double(settingsStore.settings.seekForwardSeconds))
            case .decrement: vm.seekRelative(seconds: -Double(settingsStore.settings.seekBackSeconds))
            @unknown default: break
            }
        }
    }

    private func bar(width: CGFloat, x: CGFloat) -> some View {
        let duration = max(vm.duration, 1)
        return ZStack(alignment: .leading) {
            Rectangle().fill(track)
            YTProgressLayers(vm: vm, width: width, height: thickness)
            ForEach(vm.sponsors.segments) { segment in
                Rectangle()
                    .fill(segment.category.color)
                    .frame(width: max(width * CGFloat((segment.end - segment.start) / duration), 2))
                    .offset(x: width * CGFloat(segment.start / duration))
            }
            Rectangle().fill(YTColor.brandRed).frame(width: x)
            ForEach(vm.chapters.dropFirst()) { chapter in
                Rectangle().fill(.black).frame(width: 2)
                    .offset(x: width * CGFloat(chapter.startTime / duration) - 1)
            }
            // Короткая вспышка, когда ролик скачан целиком.
            Color.clear.ytEDRFlash(on: vm.isFullyCached,
                                   enabled: vm.isFullyCached && settingsStore.settings.experimentalEDRPressGlowEnabled,
                                   tint: .blue)
        }
        .frame(width: width, height: thickness)
        .overlay(alignment: .leading) {
            Circle().fill(YTColor.brandRed)
                .frame(width: knobSize, height: knobSize)
                .ytEDRHold(vm.isScrubbing && settingsStore.settings.experimentalEDRPressGlowEnabled,
                           tint: .red, cornerRadius: knobSize / 2)
                .offset(x: x - knobSize / 2)
        }
    }

    /// Время под пальцем, но выше него: сам палец закрывает полосу.
    private func bubble(at x: CGFloat, width: CGFloat) -> some View {
        let size = CGSize(width: 92, height: 38)
        return Text(formatDuration(vm.scrubTime))
            .font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: size.width, height: size.height)
            .background(.black.opacity(0.85), in: .capsule)
            .offset(x: min(max(x - size.width / 2, 6), max(6, width - size.width - 6)))
            .transition(.opacity)
    }

    private func drag(width: CGFloat, knob: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, active, _ in active = true }
            .onChanged { touch in
                guard width > 0, vm.duration > 0 else { return }
                if grip == nil || !vm.isScrubbing {
                    grip = ScrubGrip(finger: touch.startLocation.x, knob: knob)
                    AxrHaptics.shared.perform(.contentSelection)
                    vm.beginScrubbing()
                }
                follow(touch.location.x, width)
            }
            .onEnded { touch in
                guard vm.isScrubbing else { return }
                follow(touch.location.x, width)
                grip = nil
                AxrHaptics.shared.perform(.seekCommit)
                let hadControls = vm.controlsVisible
                vm.commitScrub()
                if !hadControls { vm.hideControls() }
            }
    }

    private func follow(_ finger: CGFloat, _ width: CGFloat) {
        guard let fraction = grip?.fraction(finger: finger, width: width) else { return }
        vm.updateScrub(to: fraction * vm.duration)
    }
}
#endif
