#if os(iOS)
import SwiftUI
import AxrTubeCore

extension View {
    /// Держит список досмотренных роликов свежим, пока включено их скрытие.
    func trackCompletion(_ completion: Binding<[String: Bool]>) -> some View {
        modifier(CompletionTracking(completion: completion))
    }
}

private struct CompletionTracking: ViewModifier {
    @Binding var completion: [String: Bool]
    @Environment(SettingsStore.self) private var store

    func body(content: Content) -> some View {
        content
            .task(id: store.settings.hideWatched) { await update() }
            .onReceive(NotificationCenter.default.publisher(for: .videoStateDidChange).receive(on: RunLoop.main)) { _ in
                Task { await update() }
            }
    }

    /// Позиция сохраняется каждые несколько секунд, а лента меняется только вместе со списком.
    private func update() async {
        guard store.settings.hideWatched else { return }
        let fresh = await VideoStateStore.shared.completion()
        if fresh != completion { completion = fresh }
    }
}
#endif
