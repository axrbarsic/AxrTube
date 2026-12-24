#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Ссылки на другие ролики в последние секунды; место и размер задаёт автор в процентах.
struct EndCardsLayer: View {
    let cards: [EndCard]
    let open: (Video) -> Void

    var body: some View {
        GeometryReader { area in
            ForEach(cards) { card in
                let width = area.size.width * card.width / 100
                button(card, size: CGSize(width: width, height: width / max(card.aspectRatio, 0.1)))
                    .offset(x: area.size.width * card.left / 100, y: area.size.height * card.top / 100)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: cards.map(\.id))
        .allowsHitTesting(!cards.isEmpty)
    }

    private func button(_ card: EndCard, size: CGSize) -> some View {
        Button {
            guard let id = card.videoId else { return }
            AxrHaptics.shared.perform(.contentSelection)
            open(Video(id: id, title: card.title, channelTitle: "", thumbnailURL: card.thumbnailURL))
        } label: {
            GatedAsyncImage(url: card.thumbnailURL) { phase in
                if let picture = phase.image {
                    picture.resizable().axrVideoPreviewAppearance().scaledToFill()
                } else {
                    Color.gray.opacity(0.4)
                }
            }
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .bottom) {
                Text(card.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.white)
                    .padding(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.black.opacity(0.65))
            }
            .watchedMark(card.videoId)
            .clipShape(.rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.4)) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Следующее видео: \(card.title)")
    }
}
#endif
