#if os(iOS)
import SwiftUI
import AxrTubeCore

struct RSSFeedsView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var player
    @State private var model = RSSFeedsModel()
    @State private var isEditing = false

    private var videos: [Video] {
        FeedCatalogPolicy.visibleVideos(model.videos, showShorts: store.settings.showShorts)
            .filter { !store.settings.hideVideoPremieres || !$0.isUpcoming }
    }

    var body: some View {
        ScrollView {
            VideoGridSection(videos: videos, onSelect: { player.open(video: $0) }, catalogContext: .mediaLibrary)
            if model.isLoading, videos.isEmpty {
                ProgressView().padding(24)
            } else if model.error != nil {
                YTFeedMessage(title: "Не все ленты открылись", actionTitle: "Повторить") { Task { await model.load() } }
            } else if model.feeds.isEmpty {
                YTFeedMessage(title: "Добавьте канал ссылкой, и его ролики появятся здесь без входа в аккаунт",
                              actionTitle: "Добавить канал") { isEditing = true }
            } else if videos.isEmpty {
                YTFeedMessage(title: "Новых роликов нет", actionTitle: "Обновить") { Task { await model.load() } }
            }
        }
        .background(YTColor.background)
        .refreshable { await model.load() }
        .toolbar { Button("Каналы", systemImage: "list.bullet") { isEditing = true } }
        .sheet(isPresented: $isEditing) { RSSFeedsEditor(model: model) }
        .task { await model.load() }
        .accessibilityIdentifier("rss.view")
    }
}

/// Добавить канал, временно выключить или удалить.
private struct RSSFeedsEditor: View {
    let model: RSSFeedsModel
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var problem: String?
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ссылка на канал", text: $link)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit(add)
                    Button(isAdding ? "Проверяю…" : "Добавить", action: add).disabled(isAdding || link.isEmpty)
                } footer: {
                    if let problem { Text(problem).foregroundStyle(AxrVisualTokens.error) }
                }
                Section {
                    ForEach(model.feeds) { feed in
                        Toggle(feed.title, isOn: Binding { feed.isActive } set: { isOn in
                            AxrHaptics.shared.perform(.settingsToggle)
                            Task { await model.setActive(feed, to: isOn) }
                        })
                    }
                    .onDelete { places in
                        let removed = places.map { model.feeds[$0] }
                        Task { for feed in removed { await model.remove(feed) } }
                    }
                } footer: {
                    if !model.feeds.isEmpty { Text("Чтобы удалить канал, смахните его влево.") }
                }
            }
            .navigationTitle("Каналы RSS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
    }

    private func add() {
        guard !isAdding else { return }
        (isAdding, problem) = (true, nil)
        Task {
            do {
                try await model.add(link)
                link = ""
            } catch {
                problem = error.localizedDescription
            }
            isAdding = false
        }
    }
}
#endif
