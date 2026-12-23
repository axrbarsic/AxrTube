#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Строка поиска, голосовой ввод, фильтры и метки выбранных фильтров.
struct SearchBar: View {
    @Environment(SearchModel.self) private var search
    @Environment(\.dismiss) private var dismiss
    @FocusState.Binding var isTyping: Bool
    @State private var isListening = false
    @State private var isFiltering = false

    var body: some View {
        @Bindable var search = search
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                button("Назад", "chevron.left") { dismiss() }
                TextField("Введите запрос", text: $search.query)
                    .focused($isTyping)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit {
                        AxrHaptics.shared.perform(.searchSubmit)
                        search.search()
                    }
                    .accessibilityIdentifier("search.field")
                if !search.query.isEmpty {
                    button("Очистить", "xmark.circle.fill") {
                        search.leave()
                        isTyping = true
                    }
                }
                button("Голосовой поиск", "mic.fill") {
                    isTyping = false
                    isListening = true
                }
                button("Фильтры", "line.3.horizontal.decrease.circle\(search.filter.isDefault ? "" : ".fill")") { isFiltering = true }
            }
            .padding(.horizontal, 6)
            .axrGlassSurface(cornerRadius: 16, interactive: true)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            if search.activeQuery != nil, !search.filter.isDefault { chosenFilters }
        }
        .sheet(isPresented: $isFiltering) { SearchFilterSheet(filter: search.filter, apply: search.apply) }
        .sheet(isPresented: $isListening) { YTVoiceSearchSheet { search.search(for: $0) } }
    }

    private func button(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button {
            AxrHaptics.shared.perform(.primaryAction)
            action()
        } label: {
            Image(systemName: icon).font(.system(size: 18)).frame(width: 40, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var chosenFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(\.sortOrder)
                chip(\.uploadDate)
                chip(\.type)
                chip(\.duration)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    /// Касание снимает фильтр.
    @ViewBuilder private func chip<Option: SearchOption>(_ part: WritableKeyPath<SearchFilter, Option>) -> some View {
        let usual = SearchFilter.default[keyPath: part], chosen = search.filter[keyPath: part]
        if chosen != usual {
            Button {
                AxrHaptics.shared.perform(.filterChange)
                var filter = search.filter
                filter[keyPath: part] = usual
                search.apply(filter)
            } label: {
                HStack(spacing: 6) {
                    Text(chosen.label)
                    Image(systemName: "xmark").font(.caption2)
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(YTColor.chip, in: .rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Снять фильтр")
        }
    }
}

struct SearchFilterSheet: View {
    @State var filter: SearchFilter
    let apply: (SearchFilter) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                choice("Сортировка", $filter.sortOrder)
                choice("Дата публикации", $filter.uploadDate)
                choice("Тип", $filter.type)
                choice("Длительность", $filter.duration)
                Button("Сбросить") { filter = .default }.disabled(filter.isDefault)
            }
            .navigationTitle("Фильтры поиска")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") {
                        AxrHaptics.shared.perform(.filterApply)
                        apply(filter)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func choice<Option: SearchOption>(_ title: String, _ value: Binding<Option>) -> some View {
        Picker(title, selection: value) {
            ForEach(Array(Option.allCases), id: \.self) { Text($0.label) }
        }
    }
}
#endif
