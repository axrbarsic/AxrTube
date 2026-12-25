#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Живой осциллограф. Вид выбирается в настройках или кнопкой над ним: туман, другая живая картинка или луч со столбиками громкости.
struct CombatScope: View {
    let videoID: String
    let time: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let isCovered: Bool
    /// Что показать вместо луча, пока ролик подключается.
    let waiting: String?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SettingsStore.self) private var store
    @State private var driver = WaveformFrameDriver()
    @State private var failedStyle: AppSettings.ScopeStyle?
    /// Сколько раз окно эффекта создано заново.
    @State private var attempt = 0

    private struct Moment: Equatable {
        let videoID: String, time: TimeInterval, isRunning: Bool, reduceMotion: Bool
    }

    private var isOnScreen: Bool { scenePhase == .active && !isCovered }

    private var moment: Moment {
        Moment(videoID: videoID, time: time, isRunning: isPlaying && isOnScreen, reduceMotion: reduceMotion)
    }

    private var hasSignal: Bool { waiting == nil && driver.hasEnvelope }

    private var kind: LiveScope.Kind? {
        let style = store.settings.scopeStyle
        guard style != failedStyle else { return nil }
        return switch style {
        case .fog: .fog
        case .ridges: .waves
        case .swarm: .swarm
        case .pulse: .pulse
        case .beam: nil
        }
    }

    var body: some View {
        ZStack {
            if let kind {
                LiveScope(kind: kind, driver: driver, isPlaying: moment.isRunning && hasSignal, isVisible: isOnScreen,
                         calm: reduceMotion) {
                    if attempt < 2 { attempt += 1 } else { failedStyle = store.settings.scopeStyle }
                }
                .id("\(kind.rawValue) \(attempt)")
            } else {
                ScopeGrid()
            }
            if hasSignal, kind == nil {
                ScopeTrace(bars: driver.displayedSamples, wave: driver.waveform)
                    .opacity(isPlaying ? 1 : 0.45)
            } else if !hasSignal, let waiting {
                HStack(spacing: 10) {
                    ProgressView().tint(YTColor.accent)
                    Text(waiting).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center)
                }
                .foregroundStyle(YTColor.secondaryText)
                .padding(.horizontal, 12)
            } else if kind == nil {
                // Тишина или звук ещё не разобран: ровный луч.
                Capsule().fill(YTColor.accent.opacity(0.6)).frame(height: 2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
        .background(YTColor.chip)
        .clipShape(.rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(YTColor.divider) }
        .onChange(of: moment, initial: true) { _, _ in follow() }
        .onDisappear { driver.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in follow() }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: RunLoop.main)) { _ in follow() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(waiting ?? "Осциллограф звука")
        .accessibilityIdentifier("combat.scope")
    }

    private func follow() {
        driver.synchronize(videoID: videoID, time: time, duration: duration, running: moment.isRunning, reduceMotion: reduceMotion)
    }
}

private struct ScopeGrid: View {
    var body: some View {
        let ink = YTColor.accent
        Canvas { context, size in
            var lines = Path()
            for column in 1..<10 {
                let x = size.width * CGFloat(column) / 10
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for row in 1..<4 {
                let y = size.height * CGFloat(row) / 4
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(ink.opacity(0.14)), lineWidth: 0.5)
        }
    }
}

private struct ScopeTrace: View {
    let bars: [Float]
    let wave: [Float]

    var body: some View {
        // Цвета читаются здесь: внутри Canvas смена темы не отслеживается.
        let ink = YTColor.accent
        Canvas { context, size in
            let middle = size.height / 2
            if !bars.isEmpty {
                let step = size.width / CGFloat(bars.count)
                var columns = Path()
                for (index, level) in bars.enumerated() where level > 0 {
                    let height = max(2, CGFloat(level) * size.height * 0.86)
                    columns.addRoundedRect(in: CGRect(x: CGFloat(index) * step + 1, y: middle - height / 2,
                                                      width: max(1, step - 2), height: height),
                                           cornerSize: CGSize(width: 2, height: 2))
                }
                context.fill(columns, with: .color(ink.opacity(0.24)))
            }
            guard wave.count > 1 else { return }
            var beam = Path()
            for (index, sample) in wave.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(wave.count - 1), y: middle - CGFloat(sample) * size.height * 0.44)
                if index == 0 { beam.move(to: point) } else { beam.addLine(to: point) }
            }
            // Свечение луча двумя широкими линиями: размытие на каждом кадре грело бы телефон.
            for (width, strength) in [(9.0, 0.14), (5.0, 0.28), (2.2, 1.0)] {
                context.stroke(beam, with: .color(ink.opacity(strength)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
#endif
