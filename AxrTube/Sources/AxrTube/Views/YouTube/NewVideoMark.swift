#if os(iOS)
import SwiftUI
import AxrTubeCore

/// «Новое» на карточке ролика, которого в подписках ещё не было.
enum NewVideoMark {
    static var text: Text { Text("● Новое").fontWeight(.bold).foregroundStyle(YTColor.accent) }
}

/// Черта между новым и тем, что уже видели.
struct SeenDivider: View {
    var body: some View {
        HStack(spacing: 10) {
            line
            Text("Дальше вы уже видели").font(.footnote.weight(.medium)).foregroundStyle(YTColor.secondaryText).fixedSize()
            line
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityAddTraits(.isHeader)
    }

    private var line: some View { Rectangle().fill(YTColor.accent.opacity(0.6)).frame(height: 1) }
}

struct NewVideosHeader: View {
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(YTColor.accent).frame(width: 9, height: 9).accessibilityHidden(true)
            Text("Новое · \(count)").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(YTColor.primaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Карточка считается увиденной, когда почти вся побыла на экране пару секунд.
private struct SeenAfterPause: ViewModifier {
    let id: String
    let isTracking: Bool
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.6) { isOnScreen = $0 }
            .task(id: isOnScreen && isTracking) {
                guard isOnScreen, isTracking, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
                SubscriptionNews.shared.markShown(id)
            }
    }
}

extension View {
    func seenAfterPause(_ id: String, isTracking: Bool) -> some View { modifier(SeenAfterPause(id: id, isTracking: isTracking)) }
}
#endif
