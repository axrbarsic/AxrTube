#if os(iOS)
import SwiftUI
import UIKit

private extension Color {
    static func axrAdaptive(
        light: AxrThemeRGBA,
        dark: AxrThemeRGBA,
        matrix: AxrThemeRGBA? = nil
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? (matrix ?? dark) : light
            return UIColor(
                red: CGFloat(value.red),
                green: CGFloat(value.green),
                blue: CGFloat(value.blue),
                alpha: CGFloat(value.alpha)
            )
        })
    }
}

/// AxrTube-specific visual language. These tokens intentionally stay in the
/// app target: they encode AxrTube identity rather than reusable foundation.
enum AxrVisualTokens {
    private struct AdaptiveColor {
        let standard: Color
        let matrix: Color

        var current: Color {
            YTTheme.isMatrix ? matrix : standard
        }
    }

    private static func adaptive(_ keyPath: KeyPath<AxrThemePalette, AxrThemeRGBA>) -> AdaptiveColor {
        let light = AxrThemePalette.youTubeLight[keyPath: keyPath]
        let dark = AxrThemePalette.youTubeDark[keyPath: keyPath]
        let matrix = AxrThemePalette.iPhoneMatrix[keyPath: keyPath]
        return AdaptiveColor(
            standard: .axrAdaptive(light: light, dark: dark),
            matrix: Color(red: matrix.red, green: matrix.green, blue: matrix.blue, opacity: matrix.alpha)
        )
    }

    static var background: Color { backgroundPair.current }
    private static let backgroundPair = adaptive(\.background)
    static var backgroundDepth: Color { backgroundDepthPair.current }
    private static let backgroundDepthPair = adaptive(\.backgroundDepth)
    static var panel: Color { panelPair.current }
    private static let panelPair = adaptive(\.panel)
    static var panelElevated: Color { panelElevatedPair.current }
    private static let panelElevatedPair = adaptive(\.panelElevated)
    static var tabBar: Color { tabBarPair.current }
    private static let tabBarPair = adaptive(\.tabBar)
    static var primaryText: Color { primaryTextPair.current }
    private static let primaryTextPair = adaptive(\.primaryText)
    static var mint: Color { mintPair.current }
    private static let mintPair = adaptive(\.accent)
    static var mintSoft: Color { mintSoftPair.current }
    private static let mintSoftPair = adaptive(\.accentSoft)
    static var accentForeground: Color { accentForegroundPair.current }
    private static let accentForegroundPair = adaptive(\.accentForeground)
    static var secondaryText: Color { secondaryTextPair.current }
    private static let secondaryTextPair = adaptive(\.secondaryText)
    static var stroke: Color { strokePair.current }
    private static let strokePair = adaptive(\.stroke)
    static var success: Color { successPair.current }
    private static let successPair = adaptive(\.success)
    static var error: Color { errorPair.current }
    private static let errorPair = adaptive(\.error)
    static var disabled: Color { disabledPair.current }
    private static let disabledPair = adaptive(\.disabled)
    static let redAccent = Color(red: 0.95, green: 0.08, blue: 0.08)
    static var warning: Color { warningPair.current }
    private static let warningPair = adaptive(\.warning)
    static let radius: CGFloat = 18
    static let horizontalPadding: CGFloat = 16
}
#endif
