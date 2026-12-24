#if os(iOS)
import MetalKit
import SwiftUI
import AxrTubeCore

/// Стенограмма «Монолит»: сплошной текст без абзацев от края до края. Буквы сами меняют размер
/// и дышат голосом, под пальцем вырастают, короткое касание перематывает к слову.
struct WallScope: UIViewRepresentable {
    let transcript: SpokenTranscript
    let voice: SheetScope.Voice
    /// Место кнопок в правом верхнем углу: текст его обходит.
    let corner: CGSize
    /// Точное время звука: по нему слова загораются в тот миг, когда их произносят.
    let time: () -> TimeInterval
    let jump: (TimeInterval) -> Void
    /// Двумя пальцами развели (`true`) или свели.
    let pinch: (Bool) -> Void
    let failed: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var palette: FogPalette { YTTheme.isMatrix ? .matrix : colorScheme == .dark ? .dark : .light }

    func makeCoordinator() -> WallPainter { WallPainter() }

    func makeUIView(context: Context) -> MTKView {
        let view = EffectClock.view(scale: context.environment.displayScale)
        // Срабатывает в миг касания и тем самым не даёт странице под пальцем поехать.
        let finger = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(WallPainter.finger(_:)))
        finger.minimumPressDuration = 0
        view.addGestureRecognizer(finger)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(WallPainter.pinched(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)
        context.coordinator.start(view, failed: failed)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        (context.coordinator.jump, context.coordinator.pinch, context.coordinator.time) = (jump, pinch, time)
        context.coordinator.show(view, transcript: transcript, voice: voice, corner: corner, palette: palette)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: WallPainter) { coordinator.stop() }
}
#endif
