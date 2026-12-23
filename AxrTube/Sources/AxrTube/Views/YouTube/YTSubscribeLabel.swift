#if os(iOS)
import SwiftUI

/// Надпись кнопки подписки. Пока состояние неизвестно, кнопка ничего не утверждает,
/// а нажатие проверяет подписку ещё раз.
struct YTSubscribeLabel: View {
    let isSubscribed: Bool?

    var body: some View {
        Text(isSubscribed.map { $0 ? "Вы подписаны" : "Подписаться" } ?? "Подписка")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isSubscribed == false ? YTColor.chipSelectedText : YTColor.primaryText)
    }
}

extension View {
    func ytSubscribeCapsule(_ isSubscribed: Bool?) -> some View {
        frame(height: 36).background(isSubscribed == false ? YTColor.chipSelected : YTColor.chip, in: .capsule)
    }
}
#endif
