import Foundation

struct AxrThemeRGBA: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    private var relativeLuminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrastRatio(with other: Self) -> Double {
        let brighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (brighter + 0.05) / (darker + 0.05)
    }
}

struct AxrThemePalette: Equatable, Sendable {
    let background: AxrThemeRGBA
    let backgroundDepth: AxrThemeRGBA
    let panel: AxrThemeRGBA
    let panelElevated: AxrThemeRGBA
    let tabBar: AxrThemeRGBA
    let primaryText: AxrThemeRGBA
    let secondaryText: AxrThemeRGBA
    let accent: AxrThemeRGBA
    let accentSoft: AxrThemeRGBA
    let accentForeground: AxrThemeRGBA
    let stroke: AxrThemeRGBA
    let success: AxrThemeRGBA
    let warning: AxrThemeRGBA
    let error: AxrThemeRGBA
    let disabled: AxrThemeRGBA

    static let matrixPrimaryTextRGB: UInt32 = 0x96F5AE
    static let matrixSecondaryTextRGB: UInt32 = 0x83C697

    static let iPhoneMatrix = terminalPalette(
        primaryText: hex(matrixPrimaryTextRGB),
        secondaryText: hex(matrixSecondaryTextRGB)
    )

    private static func terminalPalette(
        primaryText: AxrThemeRGBA, secondaryText: AxrThemeRGBA
    ) -> Self {
        Self(
            background: .init(0.004, 0.020, 0.014),
            backgroundDepth: .init(0.000, 0.115, 0.058),
            panel: .init(0.010, 0.042, 0.029),
            panelElevated: .init(0.018, 0.068, 0.044),
            tabBar: .init(0.006, 0.030, 0.020),
            primaryText: primaryText,
            secondaryText: secondaryText,
            accent: .init(0.310, 1.000, 0.580),
            accentSoft: .init(0.570, 0.910, 0.690),
            accentForeground: .init(0.000, 0.090, 0.040),
            stroke: .init(0.280, 0.950, 0.550, 0.32),
            success: .init(0.310, 1.000, 0.580),
            warning: .init(1.000, 0.670, 0.240),
            error: .init(1.000, 0.310, 0.300),
            disabled: .init(0.390, 0.470, 0.420)
        )
    }

    private static func hex(_ value: UInt32, _ alpha: Double = 1) -> AxrThemeRGBA {
        .init(Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255, alpha)
    }

    static let youTubeDark = Self(
        background: hex(0x0F0F0F), backgroundDepth: hex(0x0F0F0F),
        panel: hex(0x1F1F1F), panelElevated: hex(0x272727), tabBar: hex(0x0F0F0F),
        primaryText: hex(0xF1F1F1), secondaryText: hex(0xAAAAAA),
        accent: hex(0x3EA6FF), accentSoft: hex(0x65B8FF), accentForeground: hex(0x0F0F0F),
        stroke: hex(0x3F3F3F), success: hex(0x2BA640), warning: hex(0xF9A825),
        error: hex(0xFF4E45), disabled: hex(0x717171)
    )

    static let youTubeLight = Self(
        background: hex(0xFFFFFF), backgroundDepth: hex(0xFFFFFF),
        panel: hex(0xF2F2F2), panelElevated: hex(0xF2F2F2), tabBar: hex(0xFFFFFF),
        primaryText: hex(0x0F0F0F), secondaryText: hex(0x606060),
        accent: hex(0x065FD4), accentSoft: hex(0x3EA6FF), accentForeground: hex(0xFFFFFF),
        stroke: hex(0xE5E5E5), success: hex(0x2BA640), warning: hex(0xC77C02),
        error: hex(0xCC0000), disabled: hex(0x909090)
    )
}
