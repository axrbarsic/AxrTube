#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Общий ход загрузок. Читает библиотеку сам, чтобы её частые изменения не перерисовывали весь экран.
private struct OverviewReader<Content: View>: View {
    @ViewBuilder let content: (DownloadOverview) -> Content

    @State private var library = PinnedStreamLibrary.shared
    @State private var activity = DownloadActivity.shared

    var body: some View {
        let network = NetworkPathObserver.shared
        ZStack {
            if let overview = activity.overview(library.entries, isOnline: network.isAvailable, isFree: !network.isMobile) {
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
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("downloads.progress")
        }
    }
}
#endif
