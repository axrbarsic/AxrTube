#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Недавняя история боевого режима: те же карточки, что и в лентах, без обложек.
struct YTCombatHistory: View {
    static let shown = 3

    let feed: FeedModel
    let open: (Video) -> Void

    var body: some View {
        if feed.videos.isEmpty {
            YTCombatShelfNote(feed: feed)
        } else {
            VStack(spacing: 0) {
                Rectangle().fill(YTColor.divider).frame(height: 1)
                ForEach(feed.videos.prefix(Self.shown)) { video in
                    YTVideoCard(video: video) { open(video) }
                }
            }
        }
    }
}

/// Плейлисты боевого режима: плитки в два столбца со значком вместо обложки.
struct YTCombatPlaylists: View {
    static let shown = 6

    let feed: FeedModel
    let open: (Video) -> Void

    /// «Понравившиеся» стоят отдельной строкой сразу под плитками.
    private var lists: [Video] { Array(feed.videos.filter { $0.id != "LL" }.prefix(Self.shown)) }

    var body: some View {
        if lists.isEmpty {
            YTCombatShelfNote(feed: feed)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(lists) { list in
                    let isLater = list.id == "WL"
                    Button { open(list) } label: {
                        YTCombatPlaylistTile(title: isLater ? "Смотреть позже" : list.title,
                                             icon: isLater ? "clock" : "list.bullet")
                    }
                    .buttonStyle(YTPressStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct YTCombatPlaylistTile: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(YTColor.accent)
                .frame(width: 22)
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(YTColor.primaryText)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .background(YTColor.chip, in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// Пока список идёт, не загрузился или пуст.
private struct YTCombatShelfNote: View {
    let feed: FeedModel

    var body: some View {
        HStack(spacing: 10) {
            if feed.isLoading {
                ProgressView().tint(YTColor.accent)
                Text("Загружаю")
            } else if feed.error != nil {
                Text("Не удалось загрузить")
                Button("Повторить") { Task { await feed.refresh() } }
                    .fontWeight(.semibold)
                    .foregroundStyle(YTColor.accent)
            } else {
                Text("Пока пусто")
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(YTColor.secondaryText)
        .padding(.horizontal, 16)
    }
}
#endif
