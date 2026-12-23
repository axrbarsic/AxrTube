#if os(iOS)
import SwiftUI

extension View {
    /// Короткое сообщение внизу экрана. Исчезает само, а новое сразу заменяет прежнее.
    func toast(message: Binding<String?>, duration: Double = 2, bottomPadding: CGFloat = 32) -> some View {
        overlay(alignment: .bottom) {
            ZStack {
                if let text = message.wrappedValue {
                    Text(text)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 16)
                        .background(.black.opacity(0.75), in: .rect(cornerRadius: 20))
                        .padding(.horizontal, 20)
                        .transition(.opacity)
                        .accessibilityIdentifier("toast")
                        .task(id: text) {
                            AccessibilityNotification.Announcement(text).post()
                            guard (try? await Task.sleep(for: .seconds(duration))) != nil else { return }
                            message.wrappedValue = nil
                        }
                }
            }
            .padding(.bottom, bottomPadding)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.2), value: message.wrappedValue)
        }
    }
}
#endif
