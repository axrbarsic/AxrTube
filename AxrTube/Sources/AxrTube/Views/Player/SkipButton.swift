#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Перемотка на 10 секунд. Быстрые нажатия складываются.
struct SkipButton: View {
    static let step = 10

    let vm: PlaybackViewModel
    let forward: Bool
    var size: CGFloat = 28
    /// Панель боевого режима видна всегда, и кнопки поверх неё не нужны.
    var revealsControls = true

    private var isAvailable: Bool { !vm.isLoading && vm.duration > 0 }

    var body: some View {
        Button {
            AxrHaptics.shared.perform(.seekCommit)
            vm.seekRelative(seconds: Double(forward ? Self.step : -Self.step))
            if !revealsControls { vm.hideControls() }
        } label: {
            Image(systemName: forward ? "goforward.10" : "gobackward.10")
                .font(.system(size: size, weight: .medium))
                .frame(width: 52, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(YTPressStyle())
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.35)
        .accessibilityLabel(forward ? "Вперёд на 10 секунд" : "Назад на 10 секунд")
        .accessibilityIdentifier(forward ? "player.skipForward" : "player.skipBack")
    }
}
#endif
