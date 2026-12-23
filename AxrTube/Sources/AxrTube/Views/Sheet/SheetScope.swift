#if os(iOS)
import MetalKit
import SwiftUI
import AxrTubeCore

/// Бегущая стенограмма на резиновом полотне. Дышит голосом ролика, тянется за пальцем,
/// короткое касание перематывает к фразе. Кадры берёт сама, SwiftUI ради неё ничего не пересчитывает.
struct SheetScope: UIViewRepresentable {
    /// Чей голос слушать.
    struct Voice: Equatable {
        let videoID: String, time: TimeInterval, duration: TimeInterval
        let isPlaying: Bool, isVisible: Bool
    }

    let transcript: SpokenTranscript
    let line: Int?
    let word: Int?
    let voice: Voice
    let style: SheetStyle
    let jump: (SpokenLine) -> Void
    /// Двумя пальцами развели (`true`) или свели.
    let pinch: (Bool) -> Void
    /// Видеочип отказался: вместо полотна покажут спокойный список.
    let failed: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var palette: FogPalette { YTTheme.isMatrix ? .matrix : colorScheme == .dark ? .dark : .light }

    func makeCoordinator() -> SheetPainter { SheetPainter(style: style) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = FogRenderer.pixelFormat
        view.contentScaleFactor = context.environment.displayScale
        view.autoResizeDrawable = false
        view.isPaused = true
        view.delegate = context.coordinator
        // Срабатывает в миг касания и тем самым не даёт странице под пальцем поехать.
        let finger = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(SheetPainter.finger(_:)))
        finger.minimumPressDuration = 0
        view.addGestureRecognizer(finger)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(SheetPainter.pinched(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)
        context.coordinator.start(view, failed: failed)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        (context.coordinator.jump, context.coordinator.pinch) = (jump, pinch)
        context.coordinator.show(view, transcript: transcript, line: line, word: word, voice: voice, palette: palette)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: SheetPainter) {
        coordinator.stop()
    }
}
#endif
