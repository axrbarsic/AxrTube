#if os(iOS)
import AxrTubeCore
import BackgroundTasks
import Observation
import os

/// «Докачать всё»: загрузка идёт и при свёрнутом приложении, а iPhone сам показывает её ход на экране блокировки
/// и в Dynamic Island. Остановить её можно и там, и здесь; недокачанное остаётся в очереди.
@MainActor @Observable
public final class DownloadMarathon {
    public static let shared = DownloadMarathon()

    public private(set) var isActive = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: appSubsystem, category: "Downloads")

    private static let id = (Bundle.main.bundleIdentifier ?? "") + ".downloads.all"

    /// Система требует назвать задание до конца запуска.
    public func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.id, using: .main) { task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
                self.run(task)
            }
        }
    }

    /// Только по нажатию: так требует iOS.
    func start() {
        guard !isActive, let overview = current else { return }
        SavedStreamService.shared.resume()
        let request = BGContinuedProcessingTaskRequest(identifier: Self.id, title: "Докачиваю ролики", subtitle: Self.line(overview))
        do {
            try BGTaskScheduler.shared.submit(request)
            isActive = true
            log.notice("[marathon] submitted, waiting=\(overview.waiting)")
        } catch {
            log.error("[marathon] refused: \(String(describing: error), privacy: .public)")
            SavedStreamService.shared.notice = "iPhone не разрешил загрузку в фоне. Она идёт, пока приложение открыто."
        }
    }

    func stop() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.id)
        work?.cancel()
        if work == nil { isActive = false }
    }

    private var current: DownloadOverview? {
        let entries = PinnedStreamLibrary.shared.entries
        DownloadActivity.shared.follow(entries)
        return DownloadActivity.shared.overview(entries)
    }

    private static func line(_ overview: DownloadOverview) -> String {
        "\(overview.ready) из \(overview.total) · \(overview.status)"
    }

    private func run(_ task: BGContinuedProcessingTask) {
        isActive = true
        task.progress.totalUnitCount = 1000
        log.notice("[marathon] started")
        work = Task {
            var patience = DownloadPatience(), verdict = DownloadPatience.Verdict.going
            while !Task.isCancelled {
                let overview = current
                verdict = patience.judge(overview)
                guard verdict == .going, let overview else { break }
                task.progress.completedUnitCount = Int64(overview.fraction * 1000)
                task.updateTitle("Докачиваю ролики", subtitle: Self.line(overview))
                try? await Task.sleep(for: .seconds(1))
            }
            if verdict == .finished { task.progress.completedUnitCount = 1000 }
            log.notice("[marathon] ended \(String(describing: verdict), privacy: .public) cancelled=\(Task.isCancelled)")
            task.setTaskCompleted(success: verdict == .finished)
            (work, isActive) = (nil, false)
        }
        // Остановили с экрана блокировки или система забрала время.
        task.expirationHandler = { [weak self] in Task { @MainActor in self?.work?.cancel() } }
    }
}
#endif
