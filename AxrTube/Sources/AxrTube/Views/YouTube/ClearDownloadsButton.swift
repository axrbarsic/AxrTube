#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Рубильник: одним разом убирает с телефона всё скачанное и кэш просмотра.
struct ClearDownloadsButton<Label: View>: View {
    var finished: () async -> Void = {}
    @ViewBuilder let label: Label

    @State private var library = PinnedStreamLibrary.shared
    @State private var isAsking = false
    @State private var isWorking = false
    @State private var cacheBytes: Int64 = 0

    private var news: Int64 { library.news.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        Button(role: .destructive) {
            AxrHaptics.shared.perform(.contentSelection)
            Task {
                cacheBytes = await StreamSegmentCache.shared.totalBytes()
                isAsking = true
            }
        } label: { label }
            .disabled(isWorking)
            .confirmationDialog("Очистить всё скачанное?", isPresented: $isAsking, titleVisibility: .visible) {
                Button("Удалить всё · \(YTStorageSettingsView.format(library.totalBytes + cacheBytes))", role: .destructive) { clear(.everything) }
                if !library.news.isEmpty {
                    Button("Только новинки подписок · \(YTStorageSettingsView.format(news))", role: .destructive) { clear(.newsOnly) }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Уйдут и ролики, которые вы сохранили сами. «Смотреть позже» в YouTube не изменится. Ролик, который сейчас играет, останется.")
            }
            .accessibilityIdentifier("downloads.clear")
    }

    private func clear(_ what: SavedStreamService.Clearing) {
        isWorking = true
        Task {
            await SavedStreamService.shared.clear(what)
            await finished()
            isWorking = false
        }
    }
}
#endif
