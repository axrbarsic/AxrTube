#if os(iOS)
import MetalKit
import SwiftUI

/// Живая картинка осциллографа на экране. Кадры берёт сам, поэтому SwiftUI ради него ничего не пересчитывает.
struct LiveScope: UIViewRepresentable {
    enum Kind: String {
        case fog, waves

        /// Туман размыт по природе, тройная чёткость нужна только тонким гребням.
        var sharpest: CGFloat { self == .waves ? 3 : 2 }

        @MainActor func renderer(on device: any MTLDevice) async throws -> any ScopeRenderer {
            switch self {
            case .fog: try await FogRenderer(device: device)
            case .waves: try await WavesRenderer(device: device)
            }
        }
    }

    let kind: Kind
    let driver: WaveformFrameDriver
    let isPlaying: Bool
    let isVisible: Bool
    let calm: Bool
    /// Видеочип отказался: вместо картинки покажут луч.
    let failed: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var palette: FogPalette { YTTheme.isMatrix ? .matrix : colorScheme == .dark ? .dark : .light }

    func makeCoordinator() -> Painter { Painter(kind, driver: driver) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = FogRenderer.pixelFormat
        view.contentScaleFactor = min(kind.sharpest, context.environment.displayScale)
        view.autoResizeDrawable = false
        view.isPaused = true
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        context.coordinator.start(view, failed: failed)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.show(view, isPlaying: isPlaying, isVisible: isVisible, calm: calm, palette: palette)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Painter) { coordinator.stop() }

    @MainActor
    final class Painter: NSObject, MTKViewDelegate {
        private let driver: WaveformFrameDriver
        private let kind: Kind
        private var renderer: (any ScopeRenderer)?
        private var state = FogState()
        private var palette = FogPalette.dark
        private var isPlaying = false, isVisible = true, calm = false
        private var lastFrame: CFTimeInterval = 0
        private let clock = EffectClock()
        private var sharpness: EffectSharpness

        init(_ kind: Kind, driver: WaveformFrameDriver) {
            (self.kind, self.driver) = (kind, driver)
            sharpness = EffectSharpness(kind.rawValue, lowest: 1.5)
        }

        func start(_ view: MTKView, failed: @escaping () -> Void) {
            Task { [weak self, weak view] in
                guard let kind = self?.kind, let device = view?.device, let ready = try? await kind.renderer(on: device) else { return failed() }
                guard let self, let view else { return }
                renderer = ready
                wake(view)
            }
        }

        func show(_ view: MTKView, isPlaying: Bool, isVisible: Bool, calm: Bool, palette: FogPalette) {
            (self.isPlaying, self.isVisible, self.calm, self.palette) = (isPlaying, isVisible, calm, palette)
            wake(view)
        }

        func stop() { clock.stop() }

        private func wake(_ view: MTKView) {
            // В фоне рисовать нельзя, без движения — незачем.
            let shouldRun = renderer != nil && isVisible
            guard shouldRun else { return clock.stop() }
            if !clock.isRunning { lastFrame = 0; sharpness.pause() }
            clock.start(view)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let size = CGSize(width: view.bounds.width * view.contentScaleFactor, height: view.bounds.height * view.contentScaleFactor)
            guard let renderer, isVisible, size.width >= 1, size.height >= 1 else { return }
            if view.drawableSize != size { view.drawableSize = size }
            let now = CACurrentMediaTime()
            guard sharpness.cost.hasRoom(at: now) else { return }
            state.advance(by: lastFrame > 0 ? now - lastFrame : 0, bars: driver.displayedSamples, wave: driver.waveform, bands: driver.bands,
                          isPlaying: isPlaying, calm: calm)
            lastFrame = now
            sharpness.watch(view, at: now, granted: clock.granted, itemID: "")
            let asked = CACurrentMediaTime()
            guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
            let wait = CACurrentMediaTime() - asked
            renderer.draw(state, palette: palette, sparks: !calm, size: SIMD2(Float(size.width), Float(size.height)), into: pass) {
                sharpness.cost.present(drawable, with: $0)
            }
            sharpness.cost.prepared(since: now, wait: wait)
            // Рассеялся: последний кадр остаётся на экране, заряд больше не тратится.
            if !isPlaying, state.isSettled { clock.stop() }
        }
    }
}
#endif
