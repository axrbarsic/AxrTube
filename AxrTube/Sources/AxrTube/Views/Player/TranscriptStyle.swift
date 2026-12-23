#if os(iOS)
import SwiftUI

/// Кнопка стенограммы в цветах выбранной темы.
struct TranscriptButtonStyle: ButtonStyle {
    var isMain = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isMain ? YTColor.chipSelectedText : YTColor.primaryText)
            .background(isMain ? YTColor.chipSelected : YTColor.chip, in: .capsule)
            .overlay { if YTTheme.isMatrix, !isMain { Capsule().strokeBorder(YTColor.divider) } }
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    /// Карточка состояния: «собираем», «недоступна» и подобные.
    func transcriptCard() -> some View {
        background(YTColor.elevated, in: .rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(YTColor.divider) }
    }
}
#endif
