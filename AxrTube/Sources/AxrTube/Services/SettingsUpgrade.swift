import AxrModels

/// Переводит настройки, записанные прежними версиями приложения, на нынешний вид.
enum SettingsUpgrade {
    static let latest = 6

    private static let steps: [(version: Int, change: @Sendable (inout AppSettings) -> Void)] = [
        (3, {
            $0.backgroundPlaybackEnabled = true
            $0.audioOnlyMode = false
            $0.autoplayEnabled = false
            $0.offlineAutoSaveMode = .video
        }),
        // Как в приложении YouTube: крупные карточки, Shorts видны, сохранение только по просьбе.
        // Прежние шаги 4 и 5 меняли те же поля, поэтому отдельно не нужны.
        (6, {
            $0.compactSearchCards = false
            $0.compactMediaLibraryCards = false
            $0.showShorts = true
            $0.landscapeAlwaysPlay = false
            $0.offlineAutoSaveMode = .off
            $0.miniPlayerEnabled = true
        }),
    ]

    /// Каждый шаг выполняется один раз: потом выбор человека больше не трогаем.
    static func apply(to settings: inout AppSettings) {
        for step in steps where settings.settingsVersion < step.version {
            step.change(&settings)
            settings.settingsVersion = step.version
        }
    }
}
