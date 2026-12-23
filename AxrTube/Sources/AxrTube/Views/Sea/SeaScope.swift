#if os(iOS)
import MetalKit
import SwiftUI
import AxrTubeCore

/// Стенограмма «Море слов»: фраза роем слетается из светящейся воды, а прочитанная распадается.
/// Палец разгоняет искры, короткое касание возвращает к началу фразы.
struct SeaScope: UIViewRepresentable {
    let transcript: SpokenTranscript
    let voice: SheetScope.Voice
    /// Точное время звука: по нему слова загораются в тот миг, когда их произносят.
    let time: () -> TimeInterval
    let jump: (SpokenLine) -> Void
    /// Двумя пальцами развели (`true`) или свели.
    let pinch: (Bool) -> Void
    let failed: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var palette: FogPalette { YTTheme.isMatrix ? .matrix : colorScheme == .dark ? .dark : .light }

    func makeCoordinator() -> SeaPainter { SeaPainter() }

    func makeUIView(context: Context) -> MTKView {
        let view = EffectClock.view(scale: context.environment.displayScale)
        // Срабатывает в миг касания и тем самым не даёт странице под пальцем поехать.
        let finger = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(SeaPainter.finger(_:)))
        finger.minimumPressDuration = 0
        view.addGestureRecognizer(finger)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(SeaPainter.pinched(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)
        context.coordinator.start(view, failed: failed)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        (context.coordinator.jump, context.coordinator.pinch, context.coordinator.time) = (jump, pinch, time)
        context.coordinator.show(view, transcript: transcript, voice: voice, palette: palette)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: SeaPainter) { coordinator.stop() }
}
#endif
