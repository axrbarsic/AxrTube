#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Действия под роликом: пять равных кнопок во всю ширину, всё видно без прокрутки.
struct YTWatchActions: View {
    static let radius: CGFloat = 12

    let likeStatus: LikeStatus
    let likeCount: String?
    let saveState: YTWatchDetails.SaveState
    let actions: YTWatchDetails.Actions
    let edr: Bool
    @Binding var confirmRemove: Bool

    var body: some View {
        HStack(spacing: 6) {
            button(likeStatus == .like ? "hand.thumbsup.fill" : "hand.thumbsup", likeCount ?? "Нравится",
                   isOn: likeStatus == .like, action: actions.like)
                .accessibilityLabel("Нравится")
                .ytEDRPress(edr, tint: .white)
            button(likeStatus == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown", "Не нравится",
                   isOn: likeStatus == .dislike, action: actions.dislike)
                .ytEDRPress(edr, tint: .white)
            button("arrowshape.turn.up.right", "Поделиться", action: actions.share)
            save
                .ytEDRPress(edr, tint: .blue)
                .accessibilityIdentifier("watch.download")
            button("text.quote", "Текст", action: actions.transcript)
                .accessibilityLabel("Текст видео")
                .accessibilityIdentifier("watch.transcript")
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var save: some View {
        switch saveState {
        case .none:
            // Долгое нажатие предлагает сохранить только звук.
            button("bookmark", "Сохранить") {
                AxrHaptics.shared.perform(.primaryAction)
                actions.downloadVideo()
            }
            .contentShape(.contextMenuPreview, .rect(cornerRadius: Self.radius))
            .contextMenu {
                Button(action: actions.downloadAudio) { Label("Сохранить только звук", systemImage: "headphones") }
            }
        case .saving(let fraction):
            let progress = fraction.isFinite ? min(max(fraction, 0), 0.99) : 0
            let percent = Int((progress * 100).rounded(.down))
            Button { confirmRemove = true } label: {
                YTWatchActionLabel(title: percent > 0 ? "\(percent)%" : "В очереди") {
                    ZStack {
                        Circle().stroke(YTColor.divider, lineWidth: 2.5)
                        Circle().trim(from: 0, to: progress)
                            .stroke(YTColor.cached, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.2), value: progress)
                    }
                    .frame(width: 17, height: 17)
                }
            }
            .buttonStyle(YTPressStyle())
            .accessibilityLabel(percent > 0 ? "Сохранено \(percent) процентов, ещё не готово" : "Сохранение в очереди")
        case .saved:
            button("bookmark.fill", "Сохранено", isOn: true) { confirmRemove = true }
        }
    }

    private func button(_ icon: String, _ title: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            YTWatchActionLabel(title: title, isOn: isOn) { Image(systemName: icon).font(.system(size: 18)) }
        }
        .buttonStyle(YTPressStyle())
    }
}

/// Значок над подписью. Подпись сжимается, а не обрезается, если экран узкий.
struct YTWatchActionLabel<Icon: View>: View {
    let title: String
    var isOn = false
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(spacing: 4) {
            icon.frame(height: 20)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(isOn ? YTColor.accent : YTColor.primaryText)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(YTColor.chip, in: .rect(cornerRadius: YTWatchActions.radius, style: .continuous))
        .contentShape(Rectangle())
    }
}
#endif
