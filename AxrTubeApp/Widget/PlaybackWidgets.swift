import ActivityKit
import SwiftUI
import WidgetKit
import AxrTubeCore

@main
struct AxrTubeWidgets: WidgetBundle {
    var body: some Widget {
        LaunchWidget()
        PlaybackWidget()
    }
}

private typealias Playback = PlaybackActivityAttributes.ContentState

private extension Color {
    static let played = Color(red: 0.10, green: 0.78, blue: 0.28)
    static let left = Color(red: 1.0, green: 0.78, blue: 0.12)
}

// MARK: - Что играет: экран блокировки и Dynamic Island

struct PlaybackWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlaybackActivityAttributes.self) { activity in
            // Название и кнопки уже показывает системный плеер, здесь только ход ролика.
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    StateIcon(state: activity.state).font(.system(size: 17, weight: .semibold))
                    Text("AxrTube").font(.caption.weight(.semibold))
                }
                Times(state: activity.state)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .activityBackgroundTint(Color(.systemBackground).opacity(0.94))
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { activity in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StateIcon(state: activity.state).font(.system(size: 28, weight: .semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(activity.attributes.title.isEmpty ? "AxrTube" : activity.attributes.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Times(state: activity.state)
                    }
                    .foregroundStyle(.white)
                    .padding(.bottom, 5)
                }
            } compactLeading: {
                Bar(progress: part(of: activity.state, from: 0, to: 0.36)).frame(width: 24, height: 6)
            } compactTrailing: {
                // Полоса продолжается по другую сторону камеры.
                Bar(progress: part(of: activity.state, from: 0.36, to: 1)).frame(width: 42, height: 6)
                    .accessibilityLabel(activity.state.spoken)
            } minimal: {
                ZStack {
                    Circle().stroke(Color.left, lineWidth: 2.5)
                    Circle().trim(to: activity.state.progress).stroke(Color.played, lineWidth: 2.5).rotationEffect(.degrees(-90))
                }
                .frame(width: 15, height: 15)
                .accessibilityLabel(activity.state.spoken)
            }
            .keylineTint(.played)
        }
    }

    private func part(of state: Playback, from: Double, to: Double) -> Double {
        PlaybackLiveActivityPolicy.segmentFill(progress: state.progress, lowerBound: from, upperBound: to)
    }
}

private struct StateIcon: View {
    let state: Playback

    var body: some View {
        Image(systemName: state.isPlaying ? "play.rectangle.fill" : "pause.rectangle.fill")
            .foregroundStyle(Color.played)
            .accessibilityLabel(state.isPlaying ? "Играет" : "На паузе")
    }
}

private struct Times: View {
    let state: Playback

    var body: some View {
        VStack(spacing: 4) {
            Bar(progress: state.progress).frame(height: 6)
            HStack {
                Text(Self.clock(state.elapsed))
                Spacer()
                Text("-" + Self.clock(max(0, state.duration - state.elapsed)))
            }
            .font(.caption2.monospacedDigit())
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let time = Duration.seconds(max(0, seconds).rounded())
        return time.formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}

private struct Bar: View {
    let progress: Double

    var body: some View {
        Capsule().fill(Color.left)
            .overlay(alignment: .leading) {
                Rectangle().fill(Color.played).width(share: progress)
            }
            .clipShape(.capsule)
    }
}

private extension View {
    /// Ширина в долях родителя.
    func width(share: Double) -> some View {
        GeometryReader { area in self.frame(width: area.size.width * min(1, max(0, share))) }
    }
}

private extension Playback {
    var progress: Double { duration > 0 ? min(1, max(0, elapsed / duration)) : 0 }
    var spoken: String { "Просмотрено \(Int((progress * 100).rounded())) %" }
}

// MARK: - Виджет на экран «Домой»

/// Открывает приложение. Без обычного виджета iOS не показывает и Dynamic Island.
struct LaunchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AxrTubeLaunch", provider: Always()) { _ in
            VStack(spacing: 8) {
                Image(systemName: "play.rectangle.fill").font(.system(size: 40)).foregroundStyle(.red)
                Text("AxrTube").font(.headline)
            }
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("AxrTube")
        .description("Открывает приложение.")
        .supportedFamilies([.systemSmall])
    }
}

private struct Always: TimelineProvider {
    struct Entry: TimelineEntry { let date = Date.now }

    func placeholder(in context: Context) -> Entry { Entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry()], policy: .never))
    }
}
