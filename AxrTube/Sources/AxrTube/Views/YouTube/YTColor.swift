#if os(iOS)
import SwiftUI
import UIKit
import Observation
import os

/// Shared choice between the two iOS dark palettes. Views observe this value
/// without replacing their identity (which would discard their navigation).
final class YTTheme: Observable, Sendable {
    static let shared = YTTheme()
    static var isMatrix: Bool { shared.look.isMatrix }
    /// Обложки красим только в «Матрице» и пока это не выключили в настройках.
    static var hasGreenCovers: Bool { shared.look == Look(isMatrix: true, greenCovers: true) }

    private struct Look: Equatable { var isMatrix = false, greenCovers = true }

    private let registrar = ObservationRegistrar()
    private let state = OSAllocatedUnfairLock(initialState: Look())

    private var look: Look {
        registrar.access(self, keyPath: \.look)
        return state.withLock { $0 }
    }

    @MainActor
    func set(isMatrix: Bool, greenCovers: Bool) {
        let fresh = Look(isMatrix: isMatrix, greenCovers: greenCovers)
        guard look != fresh else { return }
        registrar.withMutation(of: self, keyPath: \.look) { state.withLock { $0 = fresh } }
    }

    /// Original AxrTube «Матрица» thumbnail look: monochrome, a little
    /// more contrast, multiplied by pale green.
    static let matrixThumbnailTint = Color(red: 0.76, green: 1.00, blue: 0.82)
}

enum YTColor {
    // «Матрица» values are the original AxrTube dark-green palette.
    static var background: Color { backgroundPair.current }
    private static let backgroundPair = adaptive(dark: 0x0F0F0F, light: 0xFFFFFF, matrix: 0x010504)
    static var elevated: Color { elevatedPair.current }
    private static let elevatedPair = adaptive(dark: 0x212121, light: 0xFFFFFF, matrix: 0x05110B)
    static var chip: Color { chipPair.current }
    private static let chipPair = adaptive(dark: 0x272727, light: 0xF2F2F2, matrix: 0x05110B)
    static var chipSelected: Color { chipSelectedPair.current }
    private static let chipSelectedPair = adaptive(dark: 0xF1F1F1, light: 0x0F0F0F, matrix: 0x4FFF94)
    static var chipSelectedText: Color { chipSelectedTextPair.current }
    private static let chipSelectedTextPair = adaptive(dark: 0x0F0F0F, light: 0xFFFFFF, matrix: 0x00170A)
    static var primaryText: Color { primaryTextPair.current }
    private static let primaryTextPair = adaptive(dark: 0xF1F1F1, light: 0x0F0F0F, matrix: AxrThemePalette.matrixPrimaryTextRGB)
    static let matrixBodyText = Color(hex: AxrThemePalette.matrixPrimaryTextRGB)
    /// Text on darker thumbnail overlays. Keep neutral white in other themes.
    static var previewTitle: Color { YTTheme.isMatrix ? matrixBodyText : .white }
    static var secondaryText: Color { secondaryTextPair.current }
    private static let secondaryTextPair = adaptive(dark: 0xAAAAAA, light: 0x606060, matrix: AxrThemePalette.matrixSecondaryTextRGB)
    static var placeholder: Color { placeholderPair.current }
    private static let placeholderPair = adaptive(dark: 0x272727, light: 0xE5E5E5, matrix: 0x05110B)
    static var divider: Color { dividerPair.current }
    private static let dividerPair = adaptive(dark: 0x3F3F3F, light: 0xE5E5E5, matrix: 0x1F5A34)
    /// Links and accents: YouTube blue, «Матрица» mint.
    static var accent: Color { accentPair.current }
    private static let accentPair = adaptive(dark: 0x3EA6FF, light: 0x065FD4, matrix: 0x4FFF94)
    // Полосы ролика одинаковы во всех темах: зелёные в «Матрице» сливались с остальным.
    /// Просмотренная часть.
    static let played = Color(hex: 0xFF0000)
    /// Скачанная часть: доиграет без сети.
    static let cached = Color(hex: 0x3EA6FF)
    /// Ещё не просмотренная часть полосы.
    static var track: Color { trackPair.current }
    private static let trackPair = adaptive(dark: 0x3F3F3F, light: 0xD9D9D9, matrix: 0x3F3F3F)
    static let brandRed = Color(hex: 0xFF0000)
    static let liveRed = Color(hex: 0xCC0000)

    private static let avatarPalette: [Color] = [
        0x5E35B1, 0x00897B, 0xD81B60, 0x3949AB, 0xF4511E, 0x7CB342, 0x8E24AA, 0x039BE5,
    ].map { Color(hex: $0) }

    /// Stable per-channel colour for the letter avatar.
    static func avatarFill(for title: String) -> Color {
        let sum = title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return avatarPalette[abs(sum) % avatarPalette.count]
    }

    private struct AdaptiveColor {
        let standard: Color
        let matrix: Color
        var current: Color { YTTheme.isMatrix ? matrix : standard }
    }

    private static func adaptive(dark: UInt32, light: UInt32, matrix: UInt32) -> AdaptiveColor {
        func color(darkValue: UInt32) -> Color {
            Color(UIColor { traits in
                UIColor(hex: traits.userInterfaceStyle == .dark ? darkValue : light)
            })
        }
        return AdaptiveColor(standard: color(darkValue: dark), matrix: color(darkValue: matrix))
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
#endif
