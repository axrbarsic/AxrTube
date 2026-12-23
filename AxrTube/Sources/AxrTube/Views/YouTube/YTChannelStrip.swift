#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Кружки каналов над подписками. У кого есть новое, тот обведён кольцом и стоит первым.
struct YTChannelStrip: View {
    let channels: [Channel]

    @State private var news = SubscriptionNews.shared
    @Environment(\.openScreen) private var openScreen

    private func hasNews(_ channel: Channel) -> Bool { news.hasNews(channel: channel.id, title: channel.title) }

    private var ordered: [Channel] {
        let all = PinnedChannelStore.shared.orderedChannels(channels)
        // Порядок держится на разделе «Новое», а не на открытых роликах: под пальцем ряд не прыгает.
        let first = all.filter { channel in news.items.contains { $0.channelId == channel.id || $0.channelId == nil && $0.channelTitle == channel.title } }
        return first.isEmpty ? all : first + all.filter { !first.contains($0) }
    }

    var body: some View {
        let channels = ordered
        if !channels.isEmpty {
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(channels) { item in
                            Button { openScreen(.channel(item.id, .mediaLibrary)) } label: {
                                VStack(spacing: 6) {
                                    CachedRemoteImage(url: item.thumbnailURL) { image in
                                        Image(uiImage: image).resizable().scaledToFill()
                                    } placeholder: {
                                            YTChannelAvatar(title: item.title, size: 56)
                                    }
                                    .frame(width: 56, height: 56)
                                    .clipShape(Circle())
                                    .overlay {
                                        if hasNews(item) { Circle().strokeBorder(YTColor.accent, lineWidth: 2.5).padding(-4) }
                                    }
                                    Text(item.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(YTColor.secondaryText)
                                        .lineLimit(1)
                                        .frame(width: 64)
                                }
                            }
                            .buttonStyle(YTPressStyle())
                            .accessibilityValue(hasNews(item) ? "Есть новое" : "")
                        }
                    }
                    .padding(.leading, 12)
                    .padding(.top, 4)
                }
                Button("Все") { openScreen(.section(.channels)) }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(YTColor.accent)
                    .padding(.horizontal, 14)
            }
            .padding(.vertical, 10)
        }
    }
}
#endif
