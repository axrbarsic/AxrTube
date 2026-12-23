#if os(iOS)
import SwiftUI
import AxrTubeCore

struct AudioWaveformView: View {
    @Environment(SettingsStore.self) private var settingsStore
    let videoID: String
    let playbackTime: TimeInterval
    let duration: TimeInterval
    let availableRanges: [ClosedRange<Double>]
    let isPlaying: Bool
    let isScrubbing: Bool
    let onScrubBegan: () -> Void
    let onScrubChanged: (TimeInterval) -> Void
    let onScrubEnded: () -> Void
    let onScrubCancelled: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frameDriver = WaveformFrameDriver()

    private var displayedTime: TimeInterval {
        isScrubbing ? playbackTime : frameDriver.displayedTime
    }

    var body: some View {
        VStack(spacing: 8) {
            liveScope
            AudioSeekControl(
                time: displayedTime,
                duration: duration,
                availableRanges: availableRanges,
                onScrubBegan: onScrubBegan,
                onScrubChanged: onScrubChanged,
                onScrubEnded: onScrubEnded,
                onScrubCancelled: onScrubCancelled
            )
        }
        .onAppear { synchronizeDriver() }
        .onDisappear { frameDriver.stop() }
        .onChange(of: videoID) { _, _ in synchronizeDriver() }
        .onChange(of: reduceMotion) { _, _ in synchronizeDriver() }
        .onChange(of: playbackTime) { _, _ in synchronizeDriver() }
        .onChange(of: duration) { _, _ in synchronizeDriver() }
        .onChange(of: isPlaying) { _, _ in synchronizeDriver() }
        .onChange(of: isScrubbing) { _, _ in synchronizeDriver() }
        .onChange(of: scenePhase) { _, _ in synchronizeDriver() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in synchronizeDriver() }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in synchronizeDriver() }
        .accessibilityIdentifier("downloads.audioWaveform")
    }

    private var liveScope: some View {
        ZStack {
            if frameDriver.scopeState.phase == .realEnvelope,
               !frameDriver.displayedSamples.isEmpty {
                if settingsStore.settings.oscilloscopeEnabled {
                    OscilloscopeCurve(samples: frameDriver.waveform)
                } else {
                Canvas { context, size in
                    let bars = frameDriver.displayedSamples
                    let spacing: CGFloat = 2
                    let barWidth = max(2, (size.width - CGFloat(bars.count - 1) * spacing) / CGFloat(max(1, bars.count)))
                    let gradient = Gradient(colors: [
                        AxrVisualTokens.mintSoft,
                        AxrVisualTokens.mint,
                    ])
                    for (index, sample) in bars.enumerated() where sample > 0 {
                        let height = max(2, CGFloat(sample) * (size.height - 12))
                        let x = CGFloat(index) * (barWidth + spacing)
                        let rect = CGRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: barWidth / 2),
                            with: .linearGradient(
                                gradient,
                                startPoint: CGPoint(x: rect.midX, y: rect.maxY),
                                endPoint: CGPoint(x: rect.midX, y: rect.minY)
                            )
                        )
                    }
                }
                .padding(.horizontal, 8)
                .transition(.opacity)
                }
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "waveform")
                    Text(isPlaying ? "Визуализация звука пока недоступна" : "Визуализация на паузе")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AxrVisualTokens.secondaryText)
                .transition(.opacity)
            }
        }
        .frame(height: 76)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: frameDriver.scopeState.phase)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Живой сигнал аудио")
        .accessibilityValue(
            frameDriver.scopeState.phase == .realEnvelope ? "Отображается" : "Подготовка"
        )
    }

    private func synchronizeDriver() {
        frameDriver.synchronize(
            videoID: videoID,
            time: playbackTime,
            duration: duration,
            running: isPlaying && !isScrubbing && scenePhase == .active,
            reduceMotion: reduceMotion
        )
    }
}

private struct OscilloscopeCurve: View {
    let samples: [Float]
    var body: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }
            var path = Path()
            for (index, sample) in samples.enumerated() {
                let point = CGPoint(
                    x: CGFloat(index) / CGFloat(samples.count - 1) * size.width,
                    y: size.height * (0.5 - CGFloat(sample) * 0.44)
                )
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(AxrVisualTokens.mint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityLabel("Осциллограф реального звука")
    }
}

private struct AudioSeekControl: View {
    let time: TimeInterval
    let duration: TimeInterval
    let availableRanges: [ClosedRange<Double>]
    let onScrubBegan: () -> Void
    let onScrubChanged: (TimeInterval) -> Void
    let onScrubEnded: () -> Void
    let onScrubCancelled: () -> Void

    @State private var gestureIntent: WaveformGestureIntent = .undecided
    @GestureState private var isDragging = false

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(AxrVisualTokens.stroke.opacity(0.8)).frame(height: 4)
                    if duration.isFinite, duration > 0 {
                        ForEach(Array(availableRanges.enumerated()), id: \.offset) { _, range in
                            let start = min(max(range.lowerBound / duration, 0), 1)
                            let end = min(max(range.upperBound / duration, start), 1)
                            Capsule()
                                .fill(AxrVisualTokens.mintSoft.opacity(0.55))
                                .frame(width: proxy.size.width * CGFloat(end - start), height: 4)
                                .offset(x: proxy.size.width * CGFloat(start))
                        }
                    }
                    Capsule()
                        .fill(AxrVisualTokens.mint)
                        .frame(width: proxy.size.width * CGFloat(progress), height: 4)
                    Circle()
                        .fill(AxrVisualTokens.mint)
                        .overlay(Circle().stroke(AxrVisualTokens.primaryText.opacity(0.65), lineWidth: 1))
                        .frame(width: 18, height: 18)
                        .offset(x: max(0, min(proxy.size.width - 18, proxy.size.width * CGFloat(progress) - 9)))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .simultaneousGesture(seekDrag(width: proxy.size.width))
                .simultaneousGesture(SpatialTapGesture().onEnded { value in
                    commitSeek(atX: value.location.x, width: proxy.size.width)
                })
            }
            .frame(height: 44)

            HStack {
                Text(formatPlaybackTime(time))
                Spacer()
                Text(duration > 0 ? "-\(formatPlaybackTime(max(0, duration - time)))" : "--:--")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(AxrVisualTokens.secondaryText)
        }
        .onChange(of: isDragging) { wasDragging, dragging in
            guard wasDragging, !dragging else { return }
            Task { @MainActor in
                if !isDragging { resetGesture() }
            }
        }
        .onDisappear { resetGesture() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Позиция воспроизведения")
        .accessibilityValue("\(formatPlaybackTime(time)) из \(formatPlaybackTime(duration))")
        .accessibilityAdjustableAction { direction in
            let delta: TimeInterval = direction == .increment ? 15 : -15
            commitSeek(to: min(max(time + delta, 0), max(duration, 0)))
        }
    }

    private var progress: Double {
        guard duration.isFinite, duration > 0, time.isFinite else { return 0 }
        return min(max(time / duration, 0), 1)
    }

    private func seekDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 7)
            .updating($isDragging) { _, active, _ in active = true }
            .onChanged { value in
                guard width > 0, duration.isFinite, duration > 0 else { return }
                if gestureIntent == .undecided {
                    gestureIntent = WaveformGesturePolicy.intent(
                        horizontal: Double(value.translation.width),
                        vertical: Double(value.translation.height)
                    )
                    if gestureIntent == .seek { onScrubBegan() }
                }
                guard gestureIntent == .seek else { return }
                onScrubChanged(time(atX: value.location.x, width: width))
            }
            .onEnded { _ in
                if gestureIntent == .seek { onScrubEnded() }
                gestureIntent = .undecided
            }
    }

    private func resetGesture() {
        if gestureIntent == .seek { onScrubCancelled() }
        gestureIntent = .undecided
    }

    private func commitSeek(atX x: CGFloat, width: CGFloat) {
        commitSeek(to: time(atX: x, width: width))
    }

    private func commitSeek(to target: TimeInterval) {
        guard duration > 0 else { return }
        onScrubBegan()
        onScrubChanged(target)
        onScrubEnded()
    }

    private func time(atX x: CGFloat, width: CGFloat) -> TimeInterval {
        guard width > 0, duration > 0 else { return 0 }
        return min(max(Double(x / width), 0), 1) * duration
    }
}
#endif
