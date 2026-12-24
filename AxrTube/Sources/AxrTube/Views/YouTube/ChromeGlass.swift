#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Матовое стекло верхней и нижней панелей: лента уходит под него и размыто просвечивает.
struct ChromeGlass: View {
    var body: some View {
        Rectangle().fill(.ultraThinMaterial).overlay(YTColor.background.opacity(0.35))
    }
}

extension EnvironmentValues {
    /// Сколько места снизу занимают вкладки вместе со свёрнутым роликом.
    @Entry var tabBarHeight: CGFloat = 0
}

extension View {
    /// Лента проходит под нижней панелью, но последняя строка останавливается над ней.
    func scrollsUnderTabs() -> some View { modifier(ScrollsUnderTabs()) }

    /// Верхняя панель вкладки. `extra` — строка под ней на том же стекле.
    func tabHeader(showsSettings: Bool = false, @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        let extra = extra()
        return safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                YTTopBar(showsSettings: showsSettings)
                extra
            }
            .background { ChromeGlass().ignoresSafeArea(edges: .top) }
        }
    }
}

private struct ScrollsUnderTabs: ViewModifier {
    @Environment(\.tabBarHeight) private var height
    func body(content: Content) -> some View { content.safeAreaPadding(.bottom, height) }
}

/// Ряд кнопок-фильтров с одной выбранной.
struct YTChipRow<Item: Hashable>: View {
    let items: [Item]
    let selected: Item
    let title: (Item) -> String
    var id: (Item) -> String = { _ in "" }
    let onSelect: (Item) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    let isOn = item == selected
                    Button {
                        AxrHaptics.shared.perform(.segmentSelection)
                        onSelect(item)
                    } label: {
                        Text(title(item))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(isOn ? YTColor.chipSelectedText : YTColor.primaryText)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(isOn ? YTColor.chipSelected : YTColor.chip,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(id(item))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }
}
#endif
