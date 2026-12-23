#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Ролики одним столбцом: крупные карточки или строки, как выбрано в настройках.
struct VideoGridSection: View {
    let videos: [Video]
    let onSelect: (Video) -> Void
    var loadMore: () -> Void = {}
    var catalogContext = VideoCardCatalogContext.standard
    @Environment(SettingsStore.self) private var settings

    private var style: YTVideoCard.Style {
        let isCompact = settings.settings.compactSearchCards
        return VideoCardLayoutPolicy.variant(for: catalogContext, compactCards: isCompact) == .compact ? .row : .large
    }

    var body: some View {
        let last = videos.last?.id
        LazyVStack(spacing: 0) {
            ForEach(videos) { video in
                YTVideoCard(video: video, style: style) { onSelect(video) }
                    .onAppear { if video.id == last { loadMore() } }
            }
        }
    }
}
#endif
