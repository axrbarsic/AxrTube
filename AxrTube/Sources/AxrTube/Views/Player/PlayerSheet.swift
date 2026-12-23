#if os(iOS)
import SwiftUI

/// Панель снизу поверх видео. Это не системное окно: страница ролика под ним
/// считалась бы закрытой, и воспроизведение остановилось бы.
struct PlayerSheet<Content: View>: View {
    var title: String?
    let close: () -> Void
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Закрыть")
            VStack(spacing: 0) {
                Capsule().fill(YTColor.divider).frame(width: 36, height: 4).padding(.vertical, 8)
                if let title { Text(title).font(.system(size: 16, weight: .semibold)).padding(.bottom, 8) }
                ScrollView {
                    VStack(spacing: 0) { content }
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                // Панель не выше своего содержимого, а длинный список прокручивается.
                .frame(maxHeight: min(contentHeight, 460))
            }
            .padding(.bottom, 20)
            .frame(maxWidth: 600)
            .background(YTColor.elevated, in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
            .foregroundStyle(YTColor.primaryText)
        }
        .ignoresSafeArea(edges: .bottom)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Строка панели: значок или галочка, название и значение.
struct PlayerSheetRow: View {
    var icon: String?
    let title: String
    var note: String?
    var value: String?
    var opensMore = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 18) {
                Image(systemName: icon ?? "checkmark").font(.system(size: 18)).frame(width: 24).opacity(icon == nil ? 0 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15))
                    if let note { Text(note).font(.system(size: 12)).foregroundStyle(YTColor.secondaryText) }
                }
                Spacer()
                if let value { Text(value).font(.system(size: 14)).foregroundStyle(YTColor.secondaryText).lineLimit(1) }
                if opensMore { Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(YTColor.secondaryText) }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
#endif
