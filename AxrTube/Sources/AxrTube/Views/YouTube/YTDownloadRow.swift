#if os(iOS)
import SwiftUI
import AxrTubeCore

/// One «Сохранённое» row in YouTube's style.
struct YTDownloadRow: View {
    struct Actions {
        var play: () -> Void
        var watchVideo: (() -> Void)?
        var transcript: () -> Void
        var download: (() -> Void)? = nil
        var delete: () -> Void
    }

    let item: DownloadLibraryItem
    let isNowPlaying: Bool
    let actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: actions.play) {
                HStack(alignment: .top, spacing: 12) {
                    thumbnail
                    info
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(YTPressStyle())
            menu
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityIdentifier("downloads.row.\(item.id)")
    }

    private var thumbnail: some View {
        ThumbnailFillView(primaryURL: item.thumbnailURL, fallbackURLs: [])
            .frame(width: 160, height: 90)
            .background(YTColor.placeholder)
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 3) {
                    if item.isAudio { Image(systemName: "music.note") }
                    if item.duration > 0 { Text(formatDuration(item.duration)) }
                }
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
                .padding(4)
            }
            .watchedMark(item.videoID)
            .overlay(alignment: .bottom) {
                if let fraction = progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(.white.opacity(0.35))
                            Rectangle().fill(YTColor.cached).frame(width: geo.size.width * fraction)
                        }
                        .frame(height: 4)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(YTColor.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(item.channelTitle)
                .font(.caption)
                .foregroundStyle(YTColor.secondaryText)
                .lineLimit(1)
            if isNowPlaying {
                Label("Сейчас играет", systemImage: "waveform")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(YTColor.brandRed)
            } else {
                Text(DownloadLibraryList.status(item))
                    .font(.caption.weight(item.state == .ready ? .regular : .medium))
                    .foregroundStyle(YTColor.secondaryText)
                    .lineLimit(1)
            }
        }
    }

    private var menu: some View {
        Menu {
            Button(action: actions.play) { Label("Слушать", systemImage: "headphones") }
            if let watchVideo = actions.watchVideo {
                Button(action: watchVideo) { Label("Смотреть видео", systemImage: "play.rectangle") }
            }
            Button(action: actions.transcript) { Label("Текст видео", systemImage: "text.quote") }
            if let url = URL(string: "https://www.youtube.com/watch?v=\(item.videoID)") {
                ShareLink(item: url) { Label("Поделиться", systemImage: "arrowshape.turn.up.right") }
            }
            if let download = actions.download {
                Button(action: download) { Label("Скачать на телефон", systemImage: "arrow.down.circle") }
            }
            Button(role: .destructive, action: actions.delete) {
                Label("Удалить из сохранённого", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .rotationEffect(.degrees(90))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(YTColor.primaryText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Действия")
    }

    private var progress: Double? {
        guard case .pending(let p) = item.state else { return nil }
        return p.isFinite ? min(max(p, 0), 0.99) : 0
    }
}
#endif
