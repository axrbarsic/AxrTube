#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Вкладка «Скачанное» боевого режима: всё, что лежит на телефоне и играет без сети.
struct YTCombatDownloadsView: View {
    @Environment(PlayerRouter.self) private var player
    @State private var library = PinnedStreamLibrary.shared

    private var items: [PinnedStream] { library.entries.sorted { $0.pinnedAt > $1.pinnedAt } }

    var body: some View {
        let items = items
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    empty
                } else {
                    HStack {
                        Text(summary(items)).foregroundStyle(YTColor.secondaryText)
                        Spacer()
                        ClearDownloadsButton { Label("Очистить", systemImage: "trash").fontWeight(.semibold) }
                            .foregroundStyle(YTColor.accent)
                    }
                    .font(.footnote)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    ForEach(items) { item in
                        let video = library.playable(item.videoId) ?? item.video
                        YTVideoCard(video: video) { player.open(video: video) }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .background(YTColor.background)
        .accessibilityIdentifier("combat.downloads")
    }

    private func summary(_ items: [PinnedStream]) -> String {
        let size = ByteCountFormatter.string(fromByteCount: library.totalBytes, countStyle: .file)
        let waiting = items.count { !$0.isComplete }
        return "\(items.count) \(YTDownloadsView.videosWord(items.count)) · \(size)"
            + (waiting > 0 ? " · докачивается \(waiting)" : "")
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(YTColor.accent)
            Text("Пока ничего не скачано")
                .font(.headline)
                .foregroundStyle(YTColor.primaryText)
            Text("Проведите по ролику влево — звук скачается целиком и будет играть без интернета. Вправо — откроется стенограмма.")
                .font(.subheadline)
                .foregroundStyle(YTColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 120)
    }
}
#endif
