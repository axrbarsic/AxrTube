#if os(iOS)
import SwiftUI

/// Прыгающие столбики: один и тот же знак на карточке в ленте и в свёрнутом плеере,
/// чтобы сразу было видно, что это один ролик. На паузе вместо них значок паузы.
struct NowPlayingBars: View {
    let state: NowPlaying
    var height: CGFloat = 16

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    /// Самое низкое и высокое положение столбика и сколько секунд он идёт между ними.
    private static let bars: [(low: CGFloat, high: CGFloat, pace: Double)] = [
        (0.30, 0.85, 0.42), (0.95, 0.35, 0.53), (0.40, 1.00, 0.36), (0.75, 0.25, 0.47),
    ]

    private var isMoving: Bool { state == .playing && !reduceMotion }

    var body: some View {
        if state == .paused {
            Image(systemName: "pause.fill").font(.system(size: height * 0.95)).frame(height: height).accessibilityHidden(true)
        } else {
            bars
        }
    }

    private var bars: some View {
        HStack(spacing: height * 0.14) {
            ForEach(Self.bars.indices, id: \.self) { index in
                let bar = Self.bars[index]
                Capsule()
                    .frame(width: height * 0.17, height: height)
                    .scaleEffect(y: isUp ? bar.high : bar.low, anchor: .bottom)
                    .animation(isMoving ? .easeInOut(duration: bar.pace).repeatForever(autoreverses: true) : .easeOut(duration: 0.25),
                               value: isUp)
            }
        }
        .frame(height: height)
        // Повторяющуюся анимацию останавливает только новый вид.
        .id(isMoving)
        .onAppear { isUp = isMoving }
        .onChange(of: isMoving) { _, moves in isUp = moves }
        .accessibilityHidden(true)
    }
}

/// Поверх обложки: она темнеет, а посередине горит знак с подписью.
struct NowPlayingCover: View {
    let state: NowPlaying
    /// В узкой строке подписи не хватает места: остаётся знак.
    var isCompact = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            HStack(spacing: 9) {
                NowPlayingBars(state: state, height: isCompact ? 18 : 22)
                if !isCompact {
                    Text(state == .playing ? "Сейчас играет" : "На паузе").font(.system(size: 17, weight: .bold))
                }
            }
            .foregroundStyle(YTColor.background)
            .padding(.horizontal, isCompact ? 11 : 16)
            .padding(.vertical, isCompact ? 9 : 11)
            .background(YTColor.accent, in: .capsule)
            .shadow(color: .black.opacity(0.5), radius: 8)
        }
    }
}

extension View {
    /// Яркая рамка вокруг всей карточки ролика, который сейчас в плеере.
    func nowPlayingFrame(_ state: NowPlaying?) -> some View {
        let shape = RoundedRectangle(cornerRadius: state == nil ? 0 : 14, style: .continuous)
        return background(YTColor.accent.opacity(state == nil ? 0 : 0.18))
            .clipShape(shape)
            .overlay { shape.strokeBorder(YTColor.accent, lineWidth: state == nil ? 0 : 4) }
            .accessibilityValue(state.map { $0 == .playing ? "Сейчас играет" : "На паузе" } ?? "")
    }
}
#endif
