import AxrTubeCore

/// Загрузка новинок, когда iPhone сам ненадолго разбудил приложение. Экрана при этом может не быть.
@MainActor
public enum NewsDownloadWork {
    /// `true`, если всё скачано; `false`, если время вышло или сеть стала платной. Начатое продолжится с того же места.
    public static func run(api: InnerTubeAPI, settings: SettingsStore, account: AuthService) async -> Bool {
        guard settings.settings.newsAutoDownload else { return true }
        if account.isSignedIn { _ = try? await account.validAccessToken() }
        guard !Task.isCancelled else { return false }
        SavedStreamService.shared.start(api: api, settings: { settings.settings }, auth: { account.authSnapshot })
        await FreshDownloads.shared.run(api, settings: settings.settings, as: account.authSnapshot)
        while !Task.isCancelled {
            guard PinnedStreamLibrary.shared.news.contains(where: { !$0.isComplete }) else { return true }
            guard NetworkPathObserver.shared.wifi == .free else { return false }
            try? await Task.sleep(for: .seconds(1))
        }
        return false
    }
}
