#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Static, inexpensive matrix-like backdrop. It never overlays videos or
/// thumbnails; screen content is composed above it.
struct AxrBackdrop: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var theme: AppSettings.ThemeName { store.settings.themeName }

    var body: some View {
        ZStack {
            AxrVisualTokens.background
            // Flat background like YouTube on iPhone; «Матрица» keeps its original backdrop.
            if YTTheme.isMatrix { matrixBackdrop }
        }
        .overlay(AxrVisualTokens.background.opacity(backdropOverlayOpacity))
        .accessibilityHidden(true)
    }

    /// The original «Матрица» backdrop: green depth gradient, corner glow, grid.
    @ViewBuilder private var matrixBackdrop: some View {
        LinearGradient(
            colors: [
                AxrVisualTokens.backgroundDepth.opacity(0.72),
                AxrVisualTokens.background.opacity(0.42),
                AxrVisualTokens.backgroundDepth.opacity(0.34)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        if !reduceTransparency {
            RadialGradient(
                colors: [AxrVisualTokens.mint.opacity(glowOpacity), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 430
            )
            Canvas { context, size in
                var path = Path()
                stride(from: 8.0, through: size.height, by: 23.0).forEach { y in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
                stride(from: 16.0, through: size.width, by: 64.0).forEach { x in
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                }
                context.stroke(path, with: .color(AxrVisualTokens.mint.opacity(0.05)), lineWidth: 0.5)
            }
        }
    }

    private var backdropOverlayOpacity: Double {
        switch theme {
        case .matrix:
            return 0.14
        case .monochrome, .timeline:
            return 0.02
        case .colorWashDark:
            return 0.12
        case .colorWashLight:
            return 0.04
        case .spatialDeck, .livingPoster, .prismRooms:
            return 0.05
        case .signalMap:
            return 0.015
        }
    }

    private var glowOpacity: Double {
        let restrained = reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
        if colorScheme == .dark { return restrained ? 0.07 : 0.12 }
        return restrained ? 0.025 : 0.045
    }
}

private struct AxrScreenSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background { AxrBackdrop().ignoresSafeArea() }
            .tint(AxrVisualTokens.mint)
    }
}

/// Applies Apple's Liquid Glass only to app chrome and custom controls. Content
/// cards deliberately use the calmer semantic material surface above.
private struct AxrGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if reduceTransparency {
                content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                content.glassEffect(interactive ? .regular.interactive() : .regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

private struct AxrLiquidButtonStyleModifier: ViewModifier {
    let prominent: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        }
    }
}

extension View {
    func axrScreenSurface() -> some View {
        modifier(AxrScreenSurfaceModifier())
    }

    func axrGlassSurface(cornerRadius: CGFloat = 18, interactive: Bool = false) -> some View {
        modifier(AxrGlassSurfaceModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func axrLiquidButtonStyle(prominent: Bool = false) -> some View {
        modifier(AxrLiquidButtonStyleModifier(prominent: prominent))
    }

}
#endif
