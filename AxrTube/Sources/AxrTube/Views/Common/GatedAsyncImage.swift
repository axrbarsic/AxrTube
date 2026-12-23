#if os(iOS)
import SwiftUI

/// `AsyncImage`, который в боевом режиме ничего не скачивает и показывает заглушку.
/// При выключении режима картинка загружается сама.
struct GatedAsyncImage<Content: View>: View {
    private let url: URL?
    private let content: (AsyncImagePhase) -> Content
    @Environment(SettingsStore.self) private var store: SettingsStore?

    init(url: URL?, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.content = content
    }

    init<Loaded: View, Placeholder: View>(
        url: URL?,
        @ViewBuilder content: @escaping (Image) -> Loaded,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) where Content == _ConditionalContent<Loaded, Placeholder> {
        self.init(url: url) { phase in
            if let image = phase.image { content(image) } else { placeholder() }
        }
    }

    var body: some View {
        AsyncImage(url: store?.settings.combatMode == true ? nil : url, content: content)
    }
}
#endif
