#if os(iOS)
import SwiftUI
import AxrTubeCore

extension Image {
    /// An iPhone Matrix style for loaded static video art only. Keeping it on
    /// Image leaves originals, placeholders, avatars and live player layers unfiltered.
    @ViewBuilder func axrVideoPreviewAppearance() -> some View {
        if YTTheme.hasGreenCovers {
            saturation(0).contrast(1.06).colorMultiply(YTTheme.matrixThumbnailTint)
        } else {
            self
        }
    }
}

// MARK: - ThumbnailFillView
//
// Fills its frame with a remote thumbnail (scaledToFill + clipped), trying
// `fallbackURLs` in order when a URL fails. On UIKit platforms images come
// from `RemoteImageLoader`: a shared in-memory + disk cache whose downloads
// survive a cell scrolling away, so a card never sticks on a spinner.

import UIKit

struct ThumbnailFillView: View {
    let primaryURL: URL?
    var fallbackURLs: [URL] = []

    var body: some View {
        GeometryReader { geo in
            CachedRemoteImage(urls: [primaryURL].compactMap { $0 } + fallbackURLs) { image in
                Image(uiImage: image)
                    .resizable()
                    .axrVideoPreviewAppearance()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            } placeholder: {
                Color.secondary.opacity(0.15)
            }
        }
    }
}

/// Remote image view backed by `RemoteImageLoader`. Shows the placeholder
/// (no spinner, like YouTube) until the first URL in `urls` that loads.
struct CachedRemoteImage<Content: View, Placeholder: View>: View {
    let urls: [URL]
    @ViewBuilder let content: (UIImage) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?
    @State private var loadedKey: [URL] = []
    @Environment(SettingsStore.self) private var store: SettingsStore?

    /// Выключение боевого режима запускает пропущенную загрузку.
    private struct Request: Equatable { let urls: [URL]; let isCombat: Bool }

    init(
        urls: [URL],
        @ViewBuilder content: @escaping (UIImage) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.urls = urls
        self.content = content
        self.placeholder = placeholder
    }

    init(
        url: URL?,
        @ViewBuilder content: @escaping (UIImage) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.init(urls: [url].compactMap { $0 }, content: content, placeholder: placeholder)
    }

    var body: some View {
        ZStack {
            if let shown = image ?? urls.lazy.compactMap(RemoteImageLoader.shared.cached).first {
                content(shown)
            } else {
                placeholder()
            }
        }
        .task(id: Request(urls: urls, isCombat: store?.settings.combatMode == true)) {
            if loadedKey != urls {
                loadedKey = urls
                image = urls.lazy.compactMap(RemoteImageLoader.shared.cached).first
            }
            guard image == nil else { return }
            for url in urls {
                if let loaded = await RemoteImageLoader.shared.image(for: url) {
                    image = loaded
                    return
                }
                if Task.isCancelled { return }
            }
        }
    }
}

#endif
