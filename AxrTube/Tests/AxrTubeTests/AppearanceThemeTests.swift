import Foundation
import SwiftUI
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore
@testable import AxrTube

@Suite("Appearance theme contract")
struct AppearanceThemeTests {
    @Test("The iPhone picker offers exactly light, dark and Matrix, while legacy system still decodes")
    func phoneThemeChoices() throws {
        #expect(AppSettings.Appearance.phoneChoices == [.light, .dark, .matrix])
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":"system","themeName":"Matrix"}"#.utf8))
        #expect(legacy.appearance == .system)
        #expect(legacy.appearance.colorScheme == nil)
        #expect(legacy.themeName == .matrix)
    }

    @Test("Pin the active phone system scheme once without resetting settings or share keys",
          arguments: [true, false])
    @MainActor
    func pinsLegacySystemAppearance(systemIsDark: Bool) throws {
        let suite = "AxrTube.PhoneThemeTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, sharedDefaults: defaults)
        store.settings.appearance = .system
        store.settings.themeName = .colorWashLight
        store.settings.autoplayEnabled = true

        store.pinLegacyPhoneAppearance(systemScheme: systemIsDark ? .dark : .light)
        let expected: AppSettings.Appearance = systemIsDark ? .dark : .light
        #expect(store.settings.appearance == expected)
        #expect(defaults.string(forKey: "axrtube_share_appearance") == expected.rawValue)
        let reopened = SettingsStore(defaults: defaults, sharedDefaults: defaults)
        reopened.pinLegacyPhoneAppearance(systemScheme: systemIsDark ? .light : .dark)
        #expect(reopened.settings.appearance == expected)
        #expect(reopened.settings.themeName == .colorWashLight)
        #expect(reopened.settings.autoplayEnabled)
    }

    @Test("An explicit phone theme survives restart and a change in system appearance",
          arguments: AppSettings.Appearance.phoneChoices)
    @MainActor
    func preservesExplicitPhoneAppearance(_ selection: AppSettings.Appearance) throws {
        let suite = "AxrTube.ExplicitPhoneThemeTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, sharedDefaults: defaults)
        store.settings.appearance = selection
        let reopened = SettingsStore(defaults: defaults, sharedDefaults: defaults)
        reopened.pinLegacyPhoneAppearance(systemScheme: selection == .light ? .dark : .light)
        #expect(reopened.settings.appearance == selection)
        #expect(defaults.string(forKey: "axrtube_share_appearance") == selection.rawValue)
    }

    @Test("Every appearance choice survives settings persistence",
          arguments: AppSettings.ThemeName.allCases)
    func appearanceRoundTrips(_ appearance: AppSettings.ThemeName) throws {
        var settings = AppSettings()
        settings.themeName = appearance

        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)

        #expect(decoded.themeName == appearance)
    }

    @Test("The retired appearance modes are replaced by complete themes")
    func completeThemeSet() {
        #expect(AppSettings().themeName == .matrix)
        #expect(AppSettings.ThemeName.allCases == [
            .matrix,
            .monochrome,
            .timeline,
            .colorWashDark,
            .colorWashLight,
            .spatialDeck,
            .livingPoster,
            .signalMap,
            .prismRooms
        ])
        #expect(AppSettings.ThemeName.matrix.colorScheme == .dark)
        #expect(AppSettings.ThemeName.colorWashDark.colorScheme == .dark)
        #expect(AppSettings.ThemeName.monochrome.colorScheme == .light)
        #expect(AppSettings.ThemeName.timeline.colorScheme == .light)
        #expect(AppSettings.ThemeName.colorWashLight.colorScheme == .light)
        #expect(AppSettings.ThemeName.spatialDeck.colorScheme == .dark)
        #expect(AppSettings.ThemeName.livingPoster.colorScheme == .dark)
        #expect(AppSettings.ThemeName.signalMap.colorScheme == .light)
        #expect(AppSettings.ThemeName.prismRooms.colorScheme == .dark)
    }

    @Test("Retired System Light Dark values migrate without resetting settings")
    func retiredModesMigrate() throws {
        for (legacy, expected) in [
            ("System", AppSettings.ThemeName.matrix),
            ("Dark", .matrix),
            ("Light", .colorWashLight)
        ] {
            let data = Data("\"\(legacy)\"".utf8)
            let decoded = try JSONDecoder().decode(AppSettings.ThemeName.self, from: data)
            #expect(decoded == expected)
        }
    }

    @Test("Both palettes meet text and selected-control contrast")
    func semanticContrast() {
        for palette in [AxrThemePalette.youTubeLight, .youTubeDark] {
            #expect(palette.primaryText.contrastRatio(with: palette.background) >= 7.0)
            #expect(palette.secondaryText.contrastRatio(with: palette.background) >= 4.5)
            #expect(palette.accentForeground.contrastRatio(with: palette.accent) >= 4.5)
        }
    }

    @Test("iPhone Matrix body text is green and remains readable on elevated panels")
    func phoneMatrixContrast() {
        let matrix = AxrThemePalette.iPhoneMatrix
        #expect(matrix.primaryText.green - matrix.primaryText.red > 0.25)
        #expect(matrix.primaryText.green - matrix.primaryText.blue > 0.2)
        #expect(matrix.primaryText.contrastRatio(with: matrix.panelElevated) >= 7.0)
        #expect(matrix.secondaryText.contrastRatio(with: matrix.panelElevated) >= 4.5)
    }

    @Test("Light and dark palettes are independent semantic surfaces")
    func palettesAreDistinct() {
        #expect(AxrThemePalette.youTubeLight.background != AxrThemePalette.youTubeDark.background)
        #expect(AxrThemePalette.youTubeLight.panel != AxrThemePalette.youTubeDark.panel)
        #expect(AxrThemePalette.youTubeLight.accent != AxrThemePalette.youTubeDark.accent)
    }
}
