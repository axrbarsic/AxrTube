#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Прошлые запросы и подсказки YouTube под строкой поиска.
struct SearchHints: View {
    @Environment(SearchModel.self) private var search
    let hideKeyboard: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !search.recent.isEmpty {
                    HStack {
                        Text("Недавние").font(.system(size: 13)).foregroundStyle(YTColor.secondaryText)
                        Spacer()
                        Button("Очистить") {
                            AxrHaptics.shared.perform(.searchHistoryDelete)
                            search.forgetAll()
                        }
                        .font(.system(size: 13))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                ForEach(search.recent) { entry in
                    row(entry.query, icon: "clock.arrow.circlepath", extra: "xmark", extraTitle: "Удалить из истории") {
                        AxrHaptics.shared.perform(.searchHistoryDelete)
                        search.forget(entry)
                    }
                }
                ForEach(search.suggestions, id: \.self) { text in
                    row(text, icon: "magnifyingglass", extra: "arrow.up.left", extraTitle: "Дополнить запрос") { search.query = text }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("search.hints")
    }

    /// Строка запускает поиск, а кнопка справа делает с запросом что-то ещё.
    private func row(_ text: String, icon: String, extra: String, extraTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Button {
                AxrHaptics.shared.perform(.searchSuggestionSelection)
                hideKeyboard()
                search.search(for: text)
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: icon).foregroundStyle(YTColor.secondaryText).frame(width: 22)
                    Text(text).font(.system(size: 16)).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16)
                .frame(minHeight: 46)
                .contentShape(.rect)
            }
            Button(action: action) {
                Image(systemName: extra).font(.system(size: 14)).foregroundStyle(YTColor.secondaryText).frame(width: 48, height: 46)
            }
            .accessibilityLabel(extraTitle)
        }
        .buttonStyle(.plain)
    }
}
#endif
