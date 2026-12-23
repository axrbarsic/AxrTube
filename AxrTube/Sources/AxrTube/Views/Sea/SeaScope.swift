#if os(iOS)
import MetalKit
import SwiftUI
import AxrTubeCore

/// Стенограмма «Море слов»: фразы поднимаются из светящейся воды и осыпаются обратно.
/// Палец разгоняет искры, короткое касание возвращает к началу фразы.
struct SeaScope: UIViewRepresentable {
    let transcript: SpokenTranscript
    let line: Int?
    let word: Int?
    let voice: SheetScope.Voice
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
        (context.coordinator.jump, context.coordinator.pinch) = (jump, pinch)
        context.coordinator.show(view, transcript: transcript, line: line, word: word, voice: voice, palette: palette)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: SeaPainter) { coordinator.stop() }
}
#endif
