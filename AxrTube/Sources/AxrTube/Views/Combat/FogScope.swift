#if os(iOS)
import MetalKit
import SwiftUI

/// Туман на экране. Кадры берёт сам, поэтому SwiftUI ради него ничего не пересчитывает.
struct FogScope: UIViewRepresentable {
    let driver: WaveformFrameDriver
    let isPlaying: Bool
    let isVisible: Bool
    let calm: Bool
    /// Видеочип отказался: вместо тумана покажут луч.
    let failed: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var palette: FogPalette { YTTheme.isMatrix ? .matrix : colorScheme == .dark ? .dark : .light }

    func makeCoordinator() -> Painter { Painter(driver: driver) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = FogRenderer.pixelFormat
        // Туман размыт по природе: тройная чёткость экрана стоила бы вдвое больше работы.
        view.contentScaleFactor = min(2, context.environment.displayScale)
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

    static func dismantleUIView(_ view: MTKView, coordinator: Painter) { view.isPaused = true }

    @MainActor
    final class Painter: NSObject, MTKViewDelegate {
        private let driver: WaveformFrameDriver
        private var renderer: FogRenderer?
        private var state = FogState()
        private var palette = FogPalette.dark
        private var isPlaying = false, isVisible = true, calm = false
        private var lastFrame: CFTimeInterval = 0

        init(driver: WaveformFrameDriver) { self.driver = driver }

        func start(_ view: MTKView, failed: @escaping () -> Void) {
            Task { [weak self, weak view] in
                guard let device = view?.device, let ready = try? await FogRenderer(device: device) else { return failed() }
                guard let self, let view else { return }
                renderer = ready
                wake(view)
            }
        }

        func show(_ view: MTKView, isPlaying: Bool, isVisible: Bool, calm: Bool, palette: FogPalette) {
            (self.isPlaying, self.isVisible, self.calm, self.palette) = (isPlaying, isVisible, calm, palette)
            wake(view)
        }

        private func wake(_ view: MTKView) {
            let info = ProcessInfo.processInfo
            let isTight = info.isLowPowerModeEnabled || info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            view.preferredFramesPerSecond = isTight || calm ? 20 : 30
            // В фоне рисовать нельзя, без движения — незачем.
            let shouldRun = renderer != nil && isVisible
            if shouldRun, view.isPaused { lastFrame = 0 }
            view.isPaused = !shouldRun
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let size = CGSize(width: view.bounds.width * view.contentScaleFactor, height: view.bounds.height * view.contentScaleFactor)
            guard let renderer, isVisible, size.width >= 1, size.height >= 1 else { return }
            if view.drawableSize != size { view.drawableSize = size }
            let now = CACurrentMediaTime()
            state.advance(by: lastFrame > 0 ? now - lastFrame : 0, bars: driver.displayedSamples, wave: driver.waveform,
                          isPlaying: isPlaying, calm: calm)
            lastFrame = now
            guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
            renderer.draw(state, palette: palette, sparks: !calm, size: SIMD2(Float(size.width), Float(size.height)), into: pass) {
                $0.present(drawable)
            }
            // Рассеялся: последний кадр остаётся на экране, заряд больше не тратится.
            if !isPlaying, state.isSettled { view.isPaused = true }
        }
    }
}
#endif
