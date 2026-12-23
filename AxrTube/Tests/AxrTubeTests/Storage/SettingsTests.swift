import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore
@testable import AxrTube

@MainActor @Suite("Настройки")
struct SettingsTests {
    private let name = "settings-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: name)! }
    private func opened() -> SettingsStore { SettingsStore(defaults: defaults, sharedDefaults: defaults) }

    @Test func newInstallLooksLikeYouTube() {
        let fresh = AppSettings()
        #expect(fresh.settingsVersion == 6 && fresh.preferredQuality == .auto && fresh.playbackSpeed == 1)
        #expect(fresh.backgroundPlaybackEnabled && fresh.sponsorBlockEnabled && fresh.showShorts)
        #expect(!fresh.compactSearchCards && !fresh.landscapeAlwaysPlay && !fresh.audioOnlyMode)
        #expect(!fresh.airPlayMixesWithOtherAudio && fresh.offlineAutoSaveMode == .off && fresh.appearance == .system)
    }

    @Test func oldVersionsMoveUpExactlyOnce() {
        var first = AppSettings()
        first.settingsVersion = 1
        first.backgroundPlaybackEnabled = false
        SettingsUpgrade.apply(to: &first)
        #expect(first.backgroundPlaybackEnabled && first.showShorts && first.settingsVersion == 6)

        var fifth = AppSettings()
        fifth.settingsVersion = 5
        fifth.compactSearchCards = true
        fifth.hideShorts = true
        fifth.landscapeAlwaysPlay = true
        fifth.offlineAutoSaveMode = .video
        fifth.backgroundPlaybackEnabled = false
        SettingsUpgrade.apply(to: &fifth)
        #expect(fifth.settingsVersion == 6 && !fifth.compactSearchCards && fifth.showShorts)
        #expect(!fifth.landscapeAlwaysPlay && fifth.offlineAutoSaveMode == .off && !fifth.backgroundPlaybackEnabled)
        fifth.compactSearchCards = true
        SettingsUpgrade.apply(to: &fifth)
        #expect(fifth.compactSearchCards)
    }

    @Test func choicesSurviveRestartUntilReset() {
        let store = opened()
        store.settings.backgroundPlaybackEnabled = false
        store.settings.autoplayEnabled = true
        store.settings.audioOnlyMode = true
        store.settings.offlineAutoSaveMode = .audio
        store.settings.appearance = .light
        let reopened = opened()
        #expect(!reopened.settings.backgroundPlaybackEnabled && reopened.settings.autoplayEnabled && reopened.settings.audioOnlyMode)
        #expect(reopened.settings.offlineAutoSaveMode == .audio && reopened.settings.appearance == .light)
        #expect(defaults.string(forKey: "axrtube_share_appearance") == AppSettings.Appearance.light.rawValue)
        reopened.reset()
        #expect(opened().settings.backgroundPlaybackEnabled && !opened().settings.audioOnlyMode)
        defaults.removePersistentDomain(forName: name)
    }
}
