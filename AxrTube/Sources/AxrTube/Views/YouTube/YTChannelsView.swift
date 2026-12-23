#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Все подписки списком, закреплённые сверху. Гость видит каналы этого устройства.
struct YTChannelsView: View {
    @Environment(AuthService.self) private var auth
    @Environment(FollowedChannelsModel.self) private var model
    @Environment(\.openScreen) private var openScreen
    @State private var pins = PinnedChannelStore.shared

    private var channels: [Channel] { pins.orderedChannels(model.channels) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Подписки")
                    .font(.system(size: 24, weight: .bold))
                    .padding(.vertical, 16)
                Text(auth.isSignedIn ? "Каналы YouTube. Закреплённые остаются наверху." : "Каналы на этом устройстве. Закреплённые остаются наверху.")
                    .font(.system(size: 13))
                    .foregroundStyle(YTColor.secondaryText)
                    .padding(.bottom, 16)

                if model.isLoading { ProgressView().frame(maxWidth: .infinity).padding() }
                if model.error != nil {
                    Text("Не удалось обновить список каналов. Сохранённые закрепления доступны ниже.")
                        .foregroundStyle(YTColor.secondaryText)
                    Button("Повторить") { Task { await model.refresh() } }
                        .frame(minHeight: 44)
                        .padding(.bottom, 12)
                }

                if channels.isEmpty && model.isLoaded && !model.isLoading {
                    Text("Здесь пока нет каналов")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    channelSection("Закреплённые", items: channels.filter { pins.contains($0.id) })
                    channelSection("Все каналы", items: channels.filter { !pins.contains($0.id) })
                }
            }
            .padding(.horizontal, 16)
        }
        .foregroundStyle(YTColor.primaryText)
        .background(YTColor.background)
        .refreshable { await model.refresh() }
        .task(id: auth.authSnapshot) { await model.open(as: auth.authSnapshot) }
        .accessibilityIdentifier("subscriptions.channels")
    }

    @ViewBuilder private func channelSection(_ title: String, items: [Channel]) -> some View {
        if !items.isEmpty {
            Text(title).font(.system(size: 20, weight: .bold)).padding(.vertical, 14)
            ForEach(items) { item in
                HStack(spacing: 8) {
                    Button {
                        openScreen(.channel(item.id, .mediaLibrary))
                    } label: {
                        Text(item.title.isEmpty ? "Канал" : item.title)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("subscriptions.channel.\(item.id)")
                    Button { pins.toggle(item) } label: {
                        Image(systemName: pins.contains(item.id) ? "star.fill" : "star")
                            .font(.system(size: 24))
                            .foregroundStyle(pins.contains(item.id) ? Color.yellow : YTColor.primaryText)
                            .frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("\(pins.contains(item.id) ? "Открепить" : "Закрепить"): \(item.title)")
                    .accessibilityAddTraits(pins.contains(item.id) ? [.isSelected] : [])
                }
                .buttonStyle(.plain)
                Rectangle().fill(YTColor.divider).frame(height: 1)
            }
        }
    }
}
#endif
