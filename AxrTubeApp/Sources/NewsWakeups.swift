import AxrTube
import BackgroundTasks

/// Просит iPhone изредка будить приложение ради новинок подписок. Когда именно, решает система:
/// короткая проверка возможна днём, долгая загрузка — на зарядке, обычно ночью.
@MainActor
enum NewsWakeups {
    private static let app = Bundle.main.bundleIdentifier ?? ""
    private static let check = app + ".news.check", download = app + ".news.download"

    /// Система требует назвать задания до конца запуска.
    static func register() {
        for name in [check, download] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: name, using: .main) { task in
                MainActor.assumeIsolated { perform(task) }
            }
        }
    }

    static func plan() {
        guard AppParts.shared.settings.settings.newsAutoDownload else {
            for name in [check, download] { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: name) }
            return
        }
        let short = BGAppRefreshTaskRequest(identifier: check)
        short.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 3600)
        let long = BGProcessingTaskRequest(identifier: download)
        long.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        long.requiresNetworkConnectivity = true
        long.requiresExternalPower = true
        // Отказ не страшен: новинки скачаются, когда приложение откроют.
        for request in [short, long] { try? BGTaskScheduler.shared.submit(request) }
    }

    private static func perform(_ task: BGTask) {
        plan()
        let parts = AppParts.shared
        let work = Task {
            let isDone = await NewsDownloadWork.run(api: parts.api, settings: parts.settings, account: parts.account)
            task.setTaskCompleted(success: isDone)
        }
        task.expirationHandler = { work.cancel() }
    }
}
