import Foundation
import Observation
import SwiftUI
import AxrTubeCore

private let log = AppLog(category: "Settings")

/// Настройки приложения. Любое изменение сразу записывается.
@MainActor @Observable
public final class SettingsStore {
    public var settings: AppSettings {
        didSet {
            if oldValue.deleteSavedAfterWatching, !settings.deleteSavedAfterWatching {
                SavedStreamService.shared.autoDeleteDisabled()
            }
            if settings.combatMode != oldValue.combatMode { applyTrafficPolicy() }
            if let changes = SettingsJournal.changes(from: oldValue, to: settings) { log.notice("[settings] \(changes)") }
            save()
        }
    }

    /// Имя уже записано на телефонах, менять его нельзя.
    private static let key = "axr_settings"
    @ObservationIgnored private let defaults: UserDefaults
    /// Общая папка с расширением «Поделиться»: оттуда оно узнаёт тему.
    @ObservationIgnored private let sharedDefaults: UserDefaults?

    public convenience init() {
        self.init(defaults: .standard, sharedDefaults: UserDefaults(suiteName: ShareIntentInbox.appGroup))
    }

    init(defaults: UserDefaults, sharedDefaults: UserDefaults? = nil) {
        (self.defaults, self.sharedDefaults) = (defaults, sharedDefaults)
        var saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? Self.initial
        let isOld = saved.settingsVersion < SettingsUpgrade.latest
        SettingsUpgrade.apply(to: &saved)
        settings = saved
        log.notice("[settings] отличия от начальных: \(SettingsJournal.summary(saved))")
        if isOld { save() } else { shareAppearance() }
        applyTrafficPolicy()
    }

    /// На новом телефоне следующий ролик сам не включается.
    private static var initial: AppSettings {
        var settings = AppSettings()
        settings.autoplayEnabled = false
        return settings
    }

    public func reset() { settings = Self.initial }

    /// Прежняя тема «как в системе» один раз превращается в ту, что сейчас на экране.
    func pinLegacyPhoneAppearance(systemScheme: ColorScheme) {
        if settings.appearance == .system {
            settings.appearance = settings.appearance.resolvedPhoneAppearance(systemScheme: systemScheme)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
        shareAppearance()
    }

    private func shareAppearance() {
        sharedDefaults?.set(settings.appearance.rawValue, forKey: "axrtube_share_appearance")
    }

    /// Правила трафика задаёт только настоящее хранилище приложения, а не временное из тестов.
    private func applyTrafficPolicy() {
        guard defaults === UserDefaults.standard else { return }
        let isEntering = settings.policy.isCombat && !PlaybackPolicy.current.isCombat
        PlaybackPolicy.apply(settings.policy)
        #if canImport(UIKit)
        if isEntering { RemoteImageLoader.shared.cancelTransfers() }
        #endif
    }
}
