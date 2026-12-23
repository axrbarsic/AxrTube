#if os(iOS)
import SwiftUI

/// Каналы, у которых рекламные вставки не пропускаются.
struct SponsorBlockExcludedChannelsView: View {
    @Environment(SettingsStore.self) private var settings

    private var channels: [(id: String, name: String)] {
        settings.settings.sponsorBlockExcludedChannels.map { ($0.key, $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let channels = channels
        List {
            ForEach(channels, id: \.id) { Text($0.name) }
                .onDelete { places in
                    for place in places { settings.settings.sponsorBlockExcludedChannels[channels[place].id] = nil }
                }
        }
        .overlay {
            if channels.isEmpty {
                ContentUnavailableView("Исключений нет", systemImage: "person.crop.circle.badge.minus", description: Text(
                    "Чтобы добавить канал, откройте его и выключите «Пропускать рекламные вставки» в меню."))
            }
        }
        .navigationTitle("Каналы-исключения")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !channels.isEmpty { EditButton() } }
    }
}
#endif
