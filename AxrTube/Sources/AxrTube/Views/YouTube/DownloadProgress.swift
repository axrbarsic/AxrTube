#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Общий ход загрузок. Читает библиотеку сам, чтобы её частые изменения не перерисовывали весь экран.
private struct OverviewReader<Content: View>: View {
    @ViewBuilder let content: (DownloadOverview) -> Content

    @State private var library = PinnedStreamLibrary.shared
    @State private var activity = DownloadActivity.shared

    var body: some View {
        ZStack {
            if let overview = activity.overview(library.entries) {
                content(overview)
            }
        }
        .onChange(of: library.entries.count { !$0.isComplete }, initial: true) { activity.follow(library.entries) }
    }
}

/// Тонкая синяя полоса над вкладками: видна отовсюду, пока что-то качается.
struct DownloadLine: View {
    var body: some View {
        OverviewReader { overview in
            GeometryReader { geo in
                Rectangle().fill(YTColor.cached)
                    .frame(width: geo.size.width * max(overview.fraction, 0.02))
                    .animation(.easeOut(duration: 0.6), value: overview.fraction)
            }
            .background(YTColor.track)
            .frame(height: 3)
            .opacity(overview.isMoving ? 1 : 0.45)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Сколько роликов ещё не докачано: число на значке вкладки.
struct DownloadCount: View {
    var body: some View {
        OverviewReader { overview in
            Text("\(overview.waiting)")
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.black)
                .padding(.horizontal, 5)
                .frame(minWidth: 17, minHeight: 17)
                .background(YTColor.cached, in: Capsule())
                .fixedSize()
                .accessibilityLabel("Осталось скачать: \(overview.waiting)")
        }
    }
}

/// Строка с подробностями вверху списка скачанного.
struct DownloadStatusRow: View {
    @State private var marathon = DownloadMarathon.shared

    var body: some View {
        OverviewReader { overview in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(overview.status, systemImage: overview.isMoving ? "arrow.down.circle.fill" : "pause.circle")
                        .foregroundStyle(YTColor.cached)
                    Spacer(minLength: 8)
                    Text("\(overview.ready) из \(overview.total)").foregroundStyle(YTColor.primaryText)
                }
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                ProgressView(value: overview.fraction).tint(YTColor.cached)
                Button {
                    AxrHaptics.shared.perform(.primaryAction)
                    marathon.isActive ? marathon.stop() : marathon.start()
                } label: {
                    Label(marathon.isActive ? "Остановить загрузку в фоне" : "Докачать всё",
                          systemImage: marathon.isActive ? "stop.fill" : "arrow.down.to.line")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(marathon.isActive ? YTColor.primaryText : .black)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(marathon.isActive ? YTColor.chip : YTColor.cached, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("downloads.all")
                Text(marathon.isActive ? "Приложение можно свернуть: ход загрузки виден на экране блокировки."
                    : "Загрузка продолжится, даже если свернуть приложение.")
                    .font(.footnote)
                    .foregroundStyle(YTColor.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .accessibilityIdentifier("downloads.progress")
        }
    }
}
#endif
