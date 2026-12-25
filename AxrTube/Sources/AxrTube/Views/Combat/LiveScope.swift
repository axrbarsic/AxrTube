#if os(iOS)
import MetalKit
import SwiftUI

/// Живая картинка осциллографа на экране. Кадры берёт сам, поэтому SwiftUI ради него ничего не пересчитывает.
struct LiveScope: UIViewRepresentable {
    enum Kind: String {
        case fog, waves, swarm, pulse

        /// Туман размыт по природе, тройная чёткость нужна гребням и мелким частицам.
        var sharpest: CGFloat { self == .fog ? 2 : 3 }

        @MainActor func renderer(on device: any MTLDevice) async throws -> any ScopeRenderer {
            switch self {
            case .fog: try await FogRenderer(device: device)
            case .waves: try await WavesRenderer(device: device)
            case .swarm: try await SwarmRenderer(device: device)
            case .pulse: try await SwarmRenderer(device: device, style: .pulse)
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
        let view = EffectClock.view(scale: min(kind.sharpest, context.environment.displayScale))
        view.isUserInteractionEnabled = false
        context.coordinator.start(view, failed: failed)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.show(view, isPlaying: isPlaying, isVisible: isVisible, calm: calm, palette: palette)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Painter) { coordinator.stop() }

    @MainActor
    final class Painter: EffectPainter {
        private let driver: WaveformFrameDriver
        private let kind: Kind
        private var renderer: (any ScopeRenderer)?
        private var state = FogState()
        private var palette = FogPalette.dark
        private var isPlaying = false, isVisible = true, calm = false
        private var lastFrame: CFTimeInterval = 0
        private let clock = EffectClock()
        private let watch: EffectWatch
        private var failed: () -> Void = {}
        private var sharpness: EffectSharpness

        init(_ kind: Kind, driver: WaveformFrameDriver) {
            (self.kind, self.driver) = (kind, driver)
            sharpness = EffectSharpness(kind.rawValue, lowest: 1.5)
            watch = EffectWatch(kind.rawValue)
        }

        func start(_ view: MTKView, failed: @escaping () -> Void) {
            self.failed = failed
            (view as? EffectView)?.onPlaced = { [weak self, weak view] in if let self, let view { wake(view) } }
            Task { [weak self, weak view] in
                guard let kind = self?.kind, view != nil else { return }
                guard let device = view?.device, let ready = try? await kind.renderer(on: device) else { return failed() }
                guard let self, let view else { return }
                renderer = ready
                wake(view)
            }
        }

        func show(_ view: MTKView, isPlaying: Bool, isVisible: Bool, calm: Bool, palette: FogPalette) {
            (self.isPlaying, self.isVisible, self.calm, self.palette) = (isPlaying, isVisible, calm, palette)
            wake(view)
        }

        func stop() { clock.stop(); watch.stop() }

        private func wake(_ view: MTKView) {
            watch.expect(isVisible, isPlaced: { [weak view] in view.map(EffectClock.isPlaced) ?? false }, state: { [weak self] in
                "художник \(self?.renderer == nil ? "не готов" : "готов"), часы \(self?.clock.isRunning == true ? "идут" : "стоят")"
            }, stuck: { [weak self] in self?.failed() })
            // В фоне рисовать нельзя, без движения — незачем.
            let shouldRun = renderer != nil && isVisible
            guard shouldRun else { return clock.stop() }
            if !clock.isRunning { lastFrame = 0; sharpness.pause() }
            clock.start(view, painter: self)
        }

        func paint(_ view: MTKView, on drawable: any CAMetalDrawable, at now: CFTimeInterval) {
            guard let renderer, isVisible else { return }
            let began = CACurrentMediaTime(), texture = drawable.texture
            state.advance(by: lastFrame > 0 ? now - lastFrame : 0, bars: driver.displayedSamples, wave: driver.waveform, bands: driver.bands,
                          isPlaying: isPlaying, calm: calm)
            lastFrame = now
            sharpness.watch(view, at: now, granted: clock.granted, itemID: "")
            renderer.draw(state, palette: palette, sparks: !calm, size: SIMD2(Float(texture.width), Float(texture.height)),
                          into: EffectClock.pass(drawable, palette.backdrop)) { watch.painted(); sharpness.cost.present(drawable, with: $0) }
            sharpness.cost.prepared(since: began)
            // Рассеялся: последний кадр остаётся на экране, заряд больше не тратится.
            if !isPlaying, state.isSettled { clock.stop() }
        }
    }
}
#endif
